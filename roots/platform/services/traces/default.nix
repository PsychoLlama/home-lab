# Traces. Whatever reports them sends them as OpenTelemetry to wherever
# the datacenter takes telemetry in, and VictoriaTraces keeps them. Few
# things do: this is for looking inside one service, not for following a
# request across many.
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
  traces = self;
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services) ingest logs;
  inherit (traces.vars) port user;
in

{
  vars = {
    # Where VictoriaTraces listens: for traces sent to it, and for
    # queries, as Jaeger would answer them, under `query`.
    port = 10428;

    # The path OpenTelemetry traces are sent to.
    otlp = "/insert/opentelemetry/v1/traces";

    # The path that answers as Jaeger's query API does.
    query = "/select/jaeger";

    # Who VictoriaTraces runs as, and who owns its data.
    user = "victoriatraces";

    # The systemd units that need the data, for whoever must hold them
    # back until its directory is there.
    systemd.services = [ "victoriatraces" ];
  };

  # Keeps the traces it is sent.
  store = define.component (input: {
    type = {
      # Where the traces are kept. It belongs to `vars.user`.
      data-dir = t.str;

      # How long they are kept: `90d`, `1y`.
      retention = t.default t.str "180d";
    };

    uses = { inherit (host) name; };

    provides =
      { name }:
      [
        (test.vm ./vm.test.nix)

        (ingest.route {
          paths = [ traces.vars.otlp ];
          inherit port;
        })

        (metrics.scrape {
          job = "victoriatraces";
          host = name;
          inherit port;
        })

        (logs.parse (logs.lib.victoria "victoriatraces.service"))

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

            services.victoriatraces = {
              enable = true;
              listenAddress = ":${toString port}";
              retentionPeriod = input.retention;

              # Its caches take 60% of memory if it finds a use for them,
              # and it shares these machines.
              extraOptions = [ "-memory.allowedBytes=256MiB" ];
            };

            systemd.services.victoriatraces.serviceConfig = {
              # A user that stays the same, so the traces can be on a
              # volume that outlives the machine's state.
              DynamicUser = lib.mkForce false;
              User = user;
              Group = user;

              # The module only keeps data under `/var/lib`, so the
              # directory is put there for it.
              BindPaths = [ "${input.data-dir}:/var/lib/${config.services.victoriatraces.stateDir}" ];
            };
          }
        ))
      ];
  });
}
