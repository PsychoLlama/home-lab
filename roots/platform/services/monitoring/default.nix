# Monitoring. VictoriaMetrics scrapes whatever the datacenter's machines
# say can be scraped, and keeps it for a while. vmalert checks it against
# the alerts they stated, and Alertmanager posts the ones that fire to the
# notifications server. Jobs that asked to be archived are exported to
# files each day, which are kept for good.
{
  lib,
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  monitoring = self;
  inherit (root)
    datacenter
    metrics
    pkgs
    python
    test
    ;
  inherit (host) nixos;
  inherit (root.services) logs notifications;
  inherit (monitoring.vars) ports user;

  # Where VictoriaMetrics answers, for what runs beside it.
  url = "http://localhost:${toString ports.metrics}";
in

{
  vars = {
    ports = {
      # VictoriaMetrics: queries, and its own UI at `/vmui`.
      metrics = 8428;

      # vmalert, to this machine only: one for metrics, one for logs.
      rules = 8880;
      log-rules = 8881;

      # Alertmanager: what is firing, and silencing it.
      alerts = 9093;
    };

    # Who VictoriaMetrics runs as, and who owns its data.
    user = "victoriametrics";

    # The systemd units that need the history, for whoever must hold them
    # back until its directory is there.
    systemd.services = [
      "victoriametrics"
      "vmalert"
    ];

    # The unit that writes the archive, for the same reason.
    archive.systemd.services = [ "metrics-archive" ];
  };

  # What monitoring says of itself. Apart from the components below, which
  # read what the datacenter says.
  offers = define.component {
    uses = { inherit (host) name; };

    provides =
      { name }:
      [
        (test.vm ./vm.test.nix)

        (metrics.scrape {
          job = "victoriametrics";
          host = name;
          port = ports.metrics;
        })

        (metrics.alert {
          name = "scrape-failing";
          expr = "up == 0";
          summary = "{{ $labels.instance }} isn't answering the {{ $labels.job }} scrape";
        })
      ];
  };

  # Scrapes, and keeps the history.
  store = define.component (input: {
    type = {
      # Where the history is kept. It belongs to `vars.user`.
      data-dir = t.str;

      # How long history is kept: `90d`, `1y`.
      retention = t.str;

      # Jobs that want a bearer token, and the secret holding it, by the
      # name it is decrypted under.
      tokens = t.attrs-of t.str;
    };

    uses = {
      targets = metrics.scrape;
    };

    provides =
      { targets }:
      let
        # A scrape job for each one stated, holding every machine that
        # offers it, by name.
        jobs = lib.mapAttrsToList (
          job: offers:
          let
            # What every machine offering a job must say alike.
            shared =
              field:
              let
                values = lib.unique (map (target: target.${field}) offers);
              in
              if lib.length values == 1 then
                lib.head values
              else
                throw "monitoring: job `${job}` is offered with several values of `${field}`: ${
                  lib.concatMapStringsSep ", " toString values
                }";

            interval = shared "interval";
          in
          {
            job_name = job;
            metrics_path = shared "path";

            static_configs = map (target: {
              targets = [
                "${if target.address == null then target.host else target.address}:${toString target.port}"
              ];
              labels.instance = target.host;
            }) (lib.sort (a: b: a.host < b.host) offers);
          }
          // lib.optionalAttrs (interval != null) { scrape_interval = interval; }
          // lib.optionalAttrs (input.tokens ? ${job}) {
            authorization.credentials_file = "/run/credentials/victoriametrics.service/${job}";
          }
        ) (lib.groupBy (target: target.job) targets);

        unknown = lib.attrNames (lib.removeAttrs input.tokens (map (job: job.job_name) jobs));
      in
      [
        (nixos.module (
          { config, ... }:

          {
            users = {
              groups.${user} = { };

              users.${user} = {
                isSystemUser = true;
                group = user;
              };
            };

            services.victoriametrics = {
              enable = true;
              listenAddress = ":${toString ports.metrics}";
              retentionPeriod = input.retention;

              # The check reads the token files, which exist only on the
              # machine.
              checkConfig = input.tokens == { };

              # Its caches take 60% of memory if it finds a use for them,
              # and it shares these machines.
              extraOptions = [
                "-memory.allowedBytes=512MiB"

                # A target that is down would be logged at every scrape. The
                # alert says so once.
                "-promscrape.suppressScrapeErrors"
              ];

              prometheusConfig = {
                global = {
                  scrape_interval = "15s";
                  scrape_timeout = "10s";
                };

                scrape_configs =
                  lib.throwIf (unknown != [ ])
                    "monitoring: a token was given for ${lib.concatStringsSep ", " unknown}, which nothing offers"
                    jobs;
              };
            };

            systemd.services.victoriametrics.serviceConfig = {
              # A user that stays the same, so the history can be on a
              # volume that outlives the machine's state.
              DynamicUser = lib.mkForce false;
              User = user;
              Group = user;

              # The module only keeps data under `/var/lib`, so the
              # directory is put there for it.
              BindPaths = [ "${input.data-dir}:/var/lib/${config.services.victoriametrics.stateDir}" ];

              LoadCredential = lib.mapAttrsToList (
                job: secret: "${job}:${config.age.secrets.${secret}.path}"
              ) input.tokens;
            };
          }
        ))
      ];
  });

  # Checks the alerts, and tells the notifications server.
  alerting = define.component (input: {
    type = {
      # The notifications topic alerts are posted to.
      topic = t.str;
    };

    uses = {
      inherit (notifications) server;
      alerts = metrics.alert;
      log-server = logs.server;
      log-alerts = logs.alert;
    };

    provides =
      {
        server,
        alerts,
        log-server,
        log-alerts,
      }:
      let
        topic = lib.throwIf (
          server == null
        ) "monitoring: the datacenter has nowhere to send notifications" "${server.url}/${input.topic}";

        # What a notification says, as templates ntfy fills in from what
        # Alertmanager sends: the alert's name, and a line for each thing
        # it found wrong.
        notification = {
          title = "{{ if eq .status \"resolved\" }}Resolved: {{ end }}{{ .groupLabels.alertname }}";
          message = "{{ range .alerts }}{{ .annotations.summary }}\n{{ end }}";
        };

        # A vmalert checking `rules` against `datasource`, and telling
        # Alertmanager.
        checks =
          {
            rules,
            datasource,
            port,
            type ? "prometheus",
            settings ? { },
          }:
          {
            enable = true;

            settings = {
              "datasource.url" = datasource;
              "rule.defaultRuleType" = type;
              "notifier.url" = [ "http://localhost:${toString ports.alerts}" ];
              "httpListenAddr" = "127.0.0.1:${toString port}";

              # How long each alert has been pending is kept with the
              # history, and survives a restart.
              "remoteWrite.url" = url;
              "remoteRead.url" = url;
            }
            // settings;

            rules.groups = [
              {
                name = "alerts";

                rules = map (alert: {
                  inherit (alert) expr "for";
                  alert = alert.name;
                  annotations.summary = alert.summary;
                }) rules;
              }
            ];
          };
      in
      [
        (nixos.module {
          services.vmalert.instances = {
            "" = checks {
              rules = alerts;
              datasource = url;
              port = ports.rules;
            };

            # The same, asked of the logs. A vmalert has one place to
            # ask, so there are two.
            logs = lib.mkIf (log-server != null) (checks {
              rules = log-alerts;
              datasource = "http://${log-server.host}:${toString log-server.port}";
              port = ports.log-rules;
              type = "vlogs";

              # Rules are checked against a moment slightly in the past,
              # to let what was scraped settle. Logs can be searched as
              # soon as they arrive.
              settings."rule.evalDelay" = "5s";
            });
          };

          # Alongside the first, which is held back until the history is
          # there to be written to.
          systemd.services.vmalert-logs = lib.mkIf (log-server != null) {
            bindsTo = [ "vmalert.service" ];
            after = [ "vmalert.service" ];
            wantedBy = lib.mkForce [ "vmalert.service" ];
          };

          services.prometheus.alertmanager = {
            enable = true;
            port = ports.alerts;

            # Alone, so it has nobody to gossip with.
            extraFlags = [ "--cluster.listen-address=" ];

            configuration = {
              route = {
                receiver = "notifications";
                group_by = [ "alertname" ];

                # Still wrong a day later: say so again.
                repeat_interval = "1d";
              };

              receivers = [
                {
                  name = "notifications";

                  # ntfy words what Alertmanager sends, from these.
                  webhook_configs = [
                    {
                      url = "${topic}?template=yes&title=${lib.escapeURL notification.title}&message=${lib.escapeURL notification.message}";
                    }
                  ];
                }
              ];
            };
          };
        })
      ];
  });

  # Exports the jobs that asked to be archived, a file for each day. See
  # `archive.py`.
  archive = define.component (input: {
    type = {
      # Where the files are kept: `<dir>/<job>/<year>/<date>.jsonl`. It is
      # made in its parent, which must be there.
      dir = t.str;
    };

    uses = {
      inherit (python) script;
      inherit (pkgs) stable;
      targets = metrics.scrape;
    };

    provides =
      {
        script,
        stable,
        targets,
      }:
      let
        jobs = lib.unique (map (target: target.job) (lib.filter (target: target.archive) targets));

        # Also a command: `metrics-archive --since 2025-11-01` writes
        # history that arrived late.
        metrics-archive = script "metrics-archive" {
          makeWrapperArgs = [
            "--set"
            "METRICS_URL"
            url

            "--set"
            "ARCHIVE_DIR"
            input.dir

            "--set"
            "ARCHIVE_JOBS"
            (lib.concatStringsSep " " jobs)
          ];
        } ./archive.py;
      in
      [
        (nixos.module {
          environment.systemPackages = [
            (stable.linkFarm "metrics-archive" { "bin/metrics-archive" = metrics-archive; })
          ];

          systemd.services.metrics-archive = {
            description = "Archive of the metrics kept for good";
            after = [ "victoriametrics.service" ];

            # Once the day is over everywhere it is counted from. A run
            # that was missed is made up for by the next.
            startAt = "*-*-* 00:30:00 UTC";

            serviceConfig = {
              Type = "oneshot";
              ExecStart = metrics-archive;

              ProtectSystem = "strict";
              ProtectHome = true;
              PrivateTmp = true;

              # The parent: the sandbox can only open what is already
              # there, and the directory may not be yet.
              ReadWritePaths = [ (dirOf input.dir) ];
            };
          };
        })
      ];
  });

  unit = define.group (input: {
    type = {
      # Each as the component it is passed to describes it.
      data-dir = t.str;
      retention = t.default t.str "1y";
      tokens = t.default (t.attrs-of t.str) { };
      topic = t.str;
      archive-dir = t.str;
    };

    includes = [
      monitoring.offers

      (monitoring.store {
        inherit (input) data-dir retention tokens;
      })

      (monitoring.alerting { inherit (input) topic; })
      (monitoring.archive { dir = input.archive-dir; })
    ];
  });
}
