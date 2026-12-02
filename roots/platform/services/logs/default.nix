# Logs. Every machine sends its journal to one that keeps them all:
# VictoriaLogs, which speaks the protocol journald uploads with. Nothing
# reaches out to collect them. A machine pushes, so the server needs to
# know none of them, and one that was cut off catches up by itself.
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
  inherit (logs.vars) port user;
in

{
  vars = {
    # Where VictoriaLogs listens: for logs sent to it, for queries, and
    # with its own UI at `/select/vmui`.
    port = 9428;

    # Who VictoriaLogs runs as, and who owns its data.
    user = "victorialogs";

    # The systemd units that need the data, for whoever must hold them
    # back until its directory is there.
    systemd.services = [ "victorialogs" ];
  };

  # The machine that keeps the datacenter's logs. Null when none does, and
  # then they stay in each machine's journal.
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

        (metrics.scrape {
          job = "victorialogs";
          host = name;
          inherit port;
        })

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

                # What a query most often narrows by: the machine and the
                # unit. Every other field of the journal is kept and can
                # be searched, only less cheaply.
                "-journald.streamFields=_HOSTNAME,_SYSTEMD_UNIT"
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

  # Sends this machine's journal to the server, when there is one.
  #
  # journald is the buffer. The uploader remembers how far it got, and
  # carries on from there once the server answers again: after an outage,
  # everything still in the journal arrives.
  ship = define.component {
    uses = {
      inherit (host) name;
      inherit (logs) server;
    };

    provides =
      { name, server }:
      [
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

        (nixos.module {
          services.journald.upload = lib.mkIf (server != null) {
            enable = true;
            settings.Upload.URL = "http://${server.host}:${toString server.port}/insert/journald";
          };

          # It exits when the server can't be reached, and is started
          # again. Slower each time, up to five minutes: a server that is
          # down for a day shouldn't fill the journal with attempts.
          systemd.services.systemd-journal-upload.serviceConfig = lib.mkIf (server != null) {
            RestartSec = lib.mkForce "5s";
            RestartSteps = 6;
            RestartMaxDelaySec = "5min";
          };
        })
      ];
  };
}
