# Monitoring, logs, traces and Grafana, and where the lab's machines send
# what they have to say. Metrics, logs and traces are each kept on a
# volume the host provides, and so are the files of what is archived for
# good, and the warehouse that answers questions of them.
{
  host,
  platform,
  types,
  self,
  define,
  ...
}:

let
  t = types;
  observability = self;
  inherit (platform)
    datacenter
    ingress
    secrets
    ;
  inherit (host) nixos;
  inherit (platform.services)
    collector
    ingest
    logs
    monitoring
    proxy
    traces
    volumes
    vpn
    warehouse
    ;
  inherit (observability.vars)
    datasources
    port
    topic
    ;

  # The mounts of the encrypted volumes holding the metrics, the logs,
  # the traces, the archive and the warehouse. What writes to one runs only
  # while it is mounted.
  volume = {
    data-dir = t.str;
    logs-dir = t.str;
    traces-dir = t.str;
    archive-dir = t.str;
    warehouse-dir = t.str;
  };
in

{
  vars = {
    # Where Grafana listens.
    port = 3000;

    # What Grafana reads from, by `uid`. Dashboards point at these, so
    # they are written down: Grafana would otherwise derive each from a
    # name, and no name could change again.
    datasources = {
      metrics = "metrics";
      logs = "logs";

      # Traces twice: one at a time, as Jaeger shows them, and every
      # span of them, to be counted as logs are.
      traces = "traces";
      spans = "spans";
    };

    # The ntfy topic alerts are posted to. Topics here are UUIDs, shown
    # under a readable name by whoever subscribes: not secret, only sure
    # to be nobody else's.
    topic = "99944418-60ba-4914-96cb-3744d8fd7de0";
  };

  # Where Grafana is and what it reads from. Dashboards are written
  # outside the datacenter, and find it by this.
  grafana = define.fact {
    type = {
      url = t.str;

      # The `uid` of each datasource panels read from.
      datasources = {
        metrics = t.str;
        logs = t.str;
        traces = t.str;
        spans = t.str;
      };
    };
  };

  main = define.component (input: {
    type = volume;

    uses = {
      inherit (datacenter) timezone zone;
      inherit (host) name;
      inherit (platform.pkgs) custom;
    };

    provides =
      {
        timezone,
        zone,
        name,
        custom,
      }:
      [
        (vpn.tag "monitoring")

        # Alerts are posted to ntfy, at the proxy.
        (vpn.server.grant {
          from.role = "monitoring";
          to.role = "ingress";
          ports = [ proxy.vars.port ];
        })

        # Every machine sends its metrics, logs and traces here: the one
        # thing each is let in for.
        (vpn.server.grant {
          from.kind = "host";
          to.node = name;
          ports = [ ingest.vars.ports.ingest ];
        })

        # The sensors can't send for themselves, and are scraped from here.
        (collector.remote true)

        (ingress.private {
          name = "grafana.${zone.domain}";
          backend = {
            host = name;
            inherit port;
          };
        })

        (logs.parse {
          unit = "grafana.service";
          format = "logfmt";

          fields = {
            level = "level";
            logger = "logger";
          };
        })

        (observability.grafana {
          url = "https://grafana.${zone.domain}";
          inherit datasources;
        })

        (nixos.module (volumes.lib.bind input.data-dir monitoring.vars.systemd))
        (nixos.module (volumes.lib.bind input.logs-dir logs.vars.systemd))
        (nixos.module (volumes.lib.bind input.traces-dir traces.vars.systemd))
        (nixos.module (volumes.lib.bind input.archive-dir monitoring.vars.archive.systemd))
        (nixos.module (volumes.lib.bind input.warehouse-dir warehouse.vars.systemd))

        (nixos.module (
          { config, pkgs, ... }:

          {
            services.grafana = {
              enable = true;

              # All of them: plugins can no longer be installed by hand. That
              # includes Prometheus, which Grafana stopped building in and
              # would otherwise fetch as it starts.
              declarativePlugins = [
                pkgs.grafanaPlugins.prometheus
                pkgs.grafanaPlugins.victoriametrics-logs-datasource
                pkgs.grafanaPlugins.jaeger
                pkgs.grafanaPlugins.grafana-metricsdrilldown-app
                custom.grafana-postgresql-datasource
              ];

              settings = {
                server = {
                  http_addr = "0.0.0.0";
                  http_port = port;
                };

                # 26.05 removed the default; read it from the agenix secret.
                security.secret_key = "$__file{${config.age.secrets.grafana-secret-key.path}}";

                # Grafana fetches a few apps of its own as it starts, into a
                # directory it can no longer write to.
                plugins.preinstall_disabled = true;

                # Times as the lab keeps them, whatever the browser says.
                date_formats = {
                  default_timezone = timezone;
                  default_week_start = "monday";
                };

                # Grafana's blog, which a browser would fetch from elsewhere.
                # A picture for each user is left on: Grafana fetches those
                # itself, from Gravatar, and hands them to the browser.
                news.news_feed_enabled = false;

                # What the lab has no use for, and Grafana's menu is
                # shorter without: moving to its cloud, its help, sharing
                # a board with whoever has the link or as a snapshot, and
                # installing plugins, which are all declared above.
                cloud_migration.enabled = false;
                help.enabled = false;
                public_dashboards.enabled = false;
                snapshots.enabled = false;
                plugins.plugin_admin_enabled = false;

                # Syncing boards with a Git repository of Grafana's own
                # choosing: they are written here, and Terraform's to
                # send. Datasources are still read from files, which
                # this doesn't govern.
                provisioning.enabled = false;

                # Nothing is told to grafana.com, nor asked of it: how
                # the lab is used, and whether anything is out of date,
                # which Nix would know first. Links asking what I think
                # of a feature go with them.
                analytics = {
                  reporting_enabled = false;
                  check_for_updates = false;
                  check_for_plugin_updates = false;
                  feedback_links_enabled = false;
                };
              };

              provision = {
                enable = true;

                datasources.settings = {
                  # Drop what is no longer listed here.
                  prune = true;

                  datasources = [
                    {
                      # VictoriaMetrics, which answers as Prometheus does.
                      name = "Metrics";
                      uid = datasources.metrics;
                      type = "prometheus";
                      access = "proxy";
                      url = "http://localhost:${toString monitoring.vars.ports.metrics}";
                    }

                    {
                      name = "Logs";
                      uid = datasources.logs;
                      type = "victoriametrics-logs-datasource";
                      access = "proxy";
                      url = "http://localhost:${toString logs.vars.port}";
                    }

                    {
                      # VictoriaTraces, which answers as Jaeger does.
                      name = "Traces";
                      uid = datasources.traces;
                      type = "jaeger";
                      access = "proxy";
                      url = "http://localhost:${toString traces.vars.port}${traces.vars.query}";
                    }

                    {
                      # The same store, answering LogsQL: it is built
                      # on VictoriaLogs, and keeps a span as an entry.
                      name = "Spans";
                      uid = datasources.spans;
                      type = "victoriametrics-logs-datasource";
                      access = "proxy";
                      url = "http://localhost:${toString traces.vars.port}";
                    }

                    {
                      # The warehouse, over its socket: Grafana is let
                      # in as the user it runs as, to read.
                      name = "Warehouse";
                      uid = "warehouse";
                      type = "grafana-postgresql-datasource";
                      access = "proxy";
                      url = warehouse.vars.socket;
                      user = "grafana";

                      jsonData = {
                        inherit (warehouse.vars) database;
                        sslmode = "disable";
                      };
                    }

                    {
                      # What is firing, and silencing it. The rules are
                      # vmalert's, and reach Grafana through `Metrics`.
                      name = "Alerts";
                      uid = "alerts";
                      type = "alertmanager";
                      access = "proxy";
                      url = "http://localhost:${toString monitoring.vars.ports.alerts}";
                      jsonData.implementation = "prometheus";
                    }
                  ];
                };
              };
            };
          }
        ))
      ];
  });

  unit = define.group (input: {
    type = volume;

    includes = [
      # Grafana secret key. Used to encrypt secrets stored in Grafana's
      # database. NixOS 26.05 dropped the built-in default, so it must be
      # supplied explicitly via a file provider.
      # Generated by: `openssl rand -base64 32`
      (secrets.use {
        name = "grafana-secret-key";
        file = ./grafana-secret-key.age;
        owner = "grafana";
        group = "grafana";
      })

      (monitoring.unit {
        inherit (input) data-dir;
        archive-dir = "${input.archive-dir}/metrics";
        inherit topic;
      })

      (logs.store { data-dir = input.logs-dir; })
      (traces.store { data-dir = input.traces-dir; })
      ingest.unit

      (warehouse.store {
        data-dir = input.warehouse-dir;
        readers = [ "grafana" ];
      })

      (warehouse.metrics { dir = "${input.archive-dir}/metrics"; })

      (observability.main {
        inherit (input)
          data-dir
          logs-dir
          traces-dir
          archive-dir
          warehouse-dir
          ;
      })
    ];
  });
}
