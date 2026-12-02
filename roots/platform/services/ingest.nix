# Where telemetry comes in. Every machine sends what it has to say to one
# port on one machine, and vmauth passes on only what a store beside it
# said it accepts. A machine can add to what is kept. It can't read it, or
# delete from it: the stores answer those elsewhere.
#
# Journals don't come this way. One is uploaded as a request that never
# ends, and journald only notes how far it got when a request ends well.
# VictoriaLogs ends them well when it stops, and vmauth turns that into a
# failure: every machine would send its whole journal again.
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
  ingest = self;
  inherit (root) datacenter;
  inherit (host) nixos;
  inherit (ingest.vars) ports;
in

{
  vars.ports = {
    # Where telemetry is sent.
    ingest = 8427;

    # vmauth's own pages, to this machine only: they would otherwise be
    # served to whoever can send.
    internal = 8426;
  };

  # The machine that takes in the datacenter's telemetry. Null when none
  # does, and then every machine keeps what it has to itself.
  server = define.fact {
    scope = datacenter.scope;
    default = null;

    type = t.optional {
      host = host.name.type;
      port = t.int;
    };
  };

  # Something a store on this machine accepts. Whoever sends it knows the
  # path, and nothing else of where it ends up.
  route = define.collection {
    scope = host.scope;

    type = {
      # The paths passed on, each a regular expression matching all of
      # one: `/insert/.*`.
      paths = t.list t.str;

      # Where the store listens, on this machine.
      port = t.int;
    };
  };

  # Takes in what the stores on this machine accept.
  unit = define.component {
    uses = {
      inherit (host) name;
      routes = ingest.route;
    };

    provides =
      { name, routes }:
      [
        (ingest.server {
          host = name;
          port = ports.ingest;
        })

        (nixos.module (
          { pkgs, ... }:

          let
            # Nobody says who they are: reaching the port at all is what
            # is granted. A path no route names is refused.
            config = (pkgs.formats.yaml { }).generate "vmauth.yaml" {
              unauthorized_user.url_map = map (route: {
                src_paths = route.paths;
                url_prefix = "http://localhost:${toString route.port}";
              }) routes;
            };
          in
          {
            systemd.services.vmauth = {
              description = "Telemetry ingest";
              wantedBy = [ "multi-user.target" ];
              after = [ "network.target" ];

              serviceConfig = {
                ExecStart = lib.concatStringsSep " " [
                  "${pkgs.victoriametrics}/bin/vmauth"
                  "-auth.config=${config}"
                  "-httpListenAddr=:${toString ports.ingest}"
                  "-httpInternalListenAddr=127.0.0.1:${toString ports.internal}"
                ];

                Restart = "always";
                RestartSec = 2;

                DynamicUser = true;
                ProtectHome = true;
                PrivateTmp = true;
                PrivateDevices = true;
              };
            };
          }
        ))
      ];
  };
}
