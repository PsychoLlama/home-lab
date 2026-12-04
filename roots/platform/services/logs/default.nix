# Logs. Every machine sends its journal to wherever the datacenter takes
# telemetry in, and VictoriaLogs keeps them all. Nothing reaches out to
# collect them. A machine pushes, so the server needs to know none of
# them, and one that was cut off catches up by itself.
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
  logs = self;
  inherit (root)
    datacenter
    metrics
    test
    ;
  inherit (host) nixos;
  inherit (root.services) collector ingest;
  inherit (logs.vars) port push user;
in

{
  vars = {
    # Where VictoriaLogs listens: for logs sent to it, for queries, and
    # with its own UI at `/select/vmui`.
    port = 9428;

    # The path logs are sent to, as they would be pushed to Loki.
    push = "/insert/loki/api/v1/push";

    # The path OpenTelemetry logs are sent to, by whatever reports them
    # that way.
    otlp = "/insert/opentelemetry/v1/logs";

    # How severe a line is, spelled one way: a Go template, given how
    # the unit spelled it.
    level = lib.concatStrings [
      "{{ $level := ToLower .Value }}"
      ''{{ if eq $level "inf" }}info''
      ''{{ else if or (eq $level "wrn") (eq $level "warning") }}warn''
      ''{{ else if eq $level "err" }}error''
      ''{{ else if eq $level "dbg" }}debug''
      "{{ else }}{{ $level }}{{ end }}"
    ];

    # Who VictoriaLogs runs as, and who owns its data.
    user = "victorialogs";

    # The systemd units that need the data, for whoever must hold them
    # back until its directory is there.
    systemd.services = [ "victorialogs" ];
  };

  lib = {
    /**
      How VictoriaLogs writes its lines, and everything else of the
      VictoriaMetrics family: tabs between when, how severe, where
      from and what.

      # Type

      ```
      victoria :: String -> Parse
      ```
    */
    victoria = unit: {
      inherit unit;
      format = "regex";
      pattern = "^\\S+\t(?P<level>\\w+)\t";
      fields.level = "level";
    };
  };

  # The machine that keeps the datacenter's logs, for whoever asks it
  # about them. Null when none does.
  server = define.fact {
    scope = datacenter.scope;
    default = null;

    type = t.optional {
      host = host.name.type;
      port = t.int;
    };
  };

  # Something in the logs worth interrupting me for. As `metrics.alert`,
  # with a LogsQL query for `expr`: each row its `stats` returns is
  # something wrong, and what it groups by is filled into `summary`.
  alert = define.collection {
    scope = datacenter.scope;
    inherit (metrics.alert) type;

    # A unit on several machines states its alerts on each.
    combine = entries: lib.unique (map (entry: entry.value) entries);
  };

  # How a unit on this machine writes its lines, for whoever sends them
  # to pick out what each says: a query then narrows by a field, where it
  # could only have searched for a word. A line that isn't written so is
  # sent as it is.
  parse = define.collection {
    scope = host.scope;

    type = {
      # The systemd unit: `coredns.service`.
      unit = t.str;

      # How a line is read. `regex` is for a line matching `pattern`.
      format = t.enum [
        "json"
        "logfmt"
        "regex"
      ];
      pattern = t.optional t.str;

      # The fields kept, each by where it is in a line: a JMESPath into
      # JSON, a key of logfmt, a named group of the pattern. One named
      # `level` is spelled as every other unit's: `warn`, never `WRN`.
      fields = t.attrs-of t.str;
    };
  };

  # Keeps the logs it is sent.
  store = define.component (input: {
    type = {
      # Where the logs are kept. It belongs to `vars.user`.
      data-dir = t.str;

      # How long they are kept: `90d`, `1y`. Older ones are refused too,
      # so a journal that goes back further is only sent in part.
      retention = t.default t.str "1y";
    };

    uses = { inherit (host) name; };

    provides =
      { name }:
      [
        (test.vm ./vm.test.nix)

        (logs.server {
          host = name;
          inherit port;
        })

        (ingest.route {
          paths = [
            push
            logs.vars.otlp
          ];
          inherit port;
        })

        (metrics.scrape {
          job = "victorialogs";
          host = name;
          inherit port;
        })

        (logs.parse (logs.lib.victoria "victorialogs.service"))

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

            services.victorialogs = {
              enable = true;
              listenAddress = ":${toString port}";

              extraOptions = [
                "-retentionPeriod=${input.retention}"

                # Its caches take 60% of memory if it finds a use for them,
                # and it shares these machines.
                "-memory.allowedBytes=512MiB"
              ];
            };

            systemd.services.victorialogs.serviceConfig = {
              # A user that stays the same, so the logs can be on a volume
              # that outlives the machine's state.
              DynamicUser = lib.mkForce false;
              User = user;
              Group = user;

              # The module only keeps data under `/var/lib`, so the
              # directory is put there for it.
              BindPaths = [ "${input.data-dir}:/var/lib/${config.services.victorialogs.stateDir}" ];
            };
          }
        ))
      ];
  });

  # What every machine's logs are watched for, and how the collector
  # that sends them writes its own.
  watch = define.component {
    uses = { inherit (host) name; };

    provides =
      { name }:
      [
        # The collector's own.
        (logs.parse {
          unit = "alloy.service";
          format = "logfmt";
          fields.level = "level";
        })

        (logs.alert.each [
          # Logs that stopped coming say nothing, least of all why. Every
          # machine logs something in half an hour, so one that hasn't is
          # down, cut off, or no longer sending.
          {
            name = "logs-silent";
            expr = ''_time:30m {_HOSTNAME="${name}"} | stats count() as entries | filter entries:0'';
            "for" = "15m";
            summary = "No logs from ${name} in half an hour";
          }

          # Looks back an hour, so that a machine catching up after a
          # short outage still gets it noticed.
          {
            name = "out-of-memory";
            expr = ''_time:1h _TRANSPORT:kernel "Out of memory" | stats by (_HOSTNAME) count() as kills | filter kills:>0'';
            "for" = "0s";
            summary = "The kernel killed a process on {{ $labels._HOSTNAME }} to free memory";
          }
        ])
      ];
  };

  # Everything a machine does about its logs.
  ship = define.group {
    includes = [
      logs.send
      logs.watch
    ];
  };

  # Sends this machine's journal to the datacenter's ingest, when there is
  # one: a pipeline of the collector's. Without, it stays in the journal.
  #
  # The journal is the buffer. Alloy remembers the entry it got to, and a
  # batch that can't be sent is tried until it can be, holding up what
  # comes after it: after an outage, everything still in the journal and
  # no older than the collector keeps anything arrives.
  send = define.component {
    uses = {
      inherit (ingest) server;
      rules = logs.parse;
    };

    provides =
      { server, rules }:
      let
        # Alloy writes strings as JSON does.
        string = builtins.toJSON;

        # An object of strings, as Alloy writes one.
        object =
          values:
          "{ ${
            lib.concatStringsSep ", " (
              lib.mapAttrsToList (key: value: "${string key} = ${string value}") values
            )
          } }";

        # What reads a line of each format, into fields by name.
        formats = {
          json = rule: ''
            stage.json {
              source      = "message"
              expressions = ${object rule.fields}
            }
          '';

          logfmt = rule: ''
            stage.logfmt {
              source  = "message"
              mapping = ${object rule.fields}
            }
          '';

          # Each group is renamed for its field when it is kept.
          regex = rule: ''
            stage.regex {
              source     = "message"
              expression = ${string rule.pattern}
            }
          '';
        };

        kept = rule: if rule.format == "regex" then rule.fields else lib.mapAttrs (_: _: "") rule.fields;

        # What reads the lines of one unit, and keeps what it found.
        stage = rule: ''
          stage.match {
            selector = ${string ''{unit="${rule.unit}"}''}

            ${formats.${rule.format} rule}
            ${lib.optionalString (rule.fields ? level) ''
              stage.template {
                source   = ${string (if rule.format == "regex" then rule.fields.level else "level")}
                template = ${string logs.vars.level}
              }
            ''}
            stage.structured_metadata {
              values = ${object (kept rule)}
            }
          }
        '';

        # An entry arrives as its journal fields, under the names journald
        # gave them. Its message is one of them, and so is what a query
        # most often narrows by: the machine and the unit. Every other
        # field is kept and can be searched, only less cheaply.
        arguments = lib.concatStringsSep "&" [
          "_msg_field=MESSAGE"
          "_stream_fields=_HOSTNAME,_SYSTEMD_UNIT"

          # Alloy's name for the pipeline, which it sends with each.
          "ignore_fields=job"
        ];
      in
      [
        (collector.pipeline.each (
          lib.optional (server != null) {
            name = "logs";

            config = ''
              // The unit an entry is from, for as long as it takes to
              // decide how to read it.
              loki.relabel "journal" {
                forward_to = []

                rule {
                  source_labels = ["__journal__systemd_unit"]
                  target_label  = "unit"
                }
              }

              loki.source.journal "journal" {
                format_as_json = true
                relabel_rules  = loki.relabel.journal.rules
                forward_to     = [loki.process.parse.receiver]

                // Further back than this is skipped, even by a machine that
                // remembers where it was.
                max_age = ${string collector.vars.buffer}
              }

              // What a unit's lines say is kept beside the entry, as
              // fields of its own. The line itself is sent unchanged.
              loki.process "parse" {
                forward_to = [loki.write.ingest.receiver]

                stage.json {
                  expressions = { message = "MESSAGE" }
                }

                ${lib.concatMapStringsSep "\n" stage (lib.sort (a: b: a.unit < b.unit) rules)}

                stage.label_drop {
                  values = ["unit"]
                }
              }

              loki.write "ingest" {
                endpoint {
                  url = ${string "http://${server.host}:${toString server.port}${push}?${arguments}"}

                  // Without end. It would give up after ten, and go on
                  // to the next batch.
                  max_backoff_retries = 0
                }
              }
            '';
          }
        ))
      ];
  };
}
