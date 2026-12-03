# Telemetry, sent rather than fetched: Grafana Alloy. Each machine scrapes
# the metrics it serves itself, and sends them to wherever the datacenter
# takes telemetry in, along with whatever else its units give Alloy to
# send. Nothing reaches in to collect, so nobody needs to be let in, and a
# machine that was cut off sends what it missed once it is back.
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
  collector = self;
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services) ingest monitoring;
  inherit (collector.vars) buffer interval timeout;
in

{
  vars = {
    # How often a target is scraped, unless it asks for less.
    interval = "15s";
    timeout = "10s";

    # How far back a machine that couldn't send still has what it scraped.
    # A limit in time is the only one Alloy has. A day of it is tens of
    # megabytes, from the machine with the most to say.
    buffer = "72h";
  };

  # Something else for Alloy to send, from whoever knows how to read it:
  # components of its configuration, in a file of their own. They are
  # named apart from every other file's.
  pipeline = define.collection {
    scope = host.scope;

    type = {
      # The file: `logs`.
      name = t.str;
      config = t.str;
    };
  };

  # Whether this machine also scrapes the targets that have an `address`:
  # what can't send for itself.
  remote = define.fact {
    scope = host.scope;
    type = t.bool;
    default = false;
  };

  unit = define.component {
    uses = {
      inherit (host) name;
      inherit (ingest) server;
      inherit (collector) remote;
      pipelines = collector.pipeline;
      targets = metrics.scrape;
    };

    provides =
      {
        name,
        server,
        remote,
        pipelines,
        targets,
      }:
      let
        mine = lib.filter (target: if target.address == null then target.host == name else remote) targets;

        # A scrape job for each one this machine has a target of.
        jobs = lib.mapAttrs (
          job: offers:
          let
            # What every target of a job must say alike.
            shared =
              field:
              let
                values = lib.unique (map (target: target.${field}) offers);
              in
              if lib.length values == 1 then
                lib.head values
              else
                throw "collector: job `${job}` is offered with several values of `${field}`: ${
                  lib.concatMapStringsSep ", " toString values
                }";
          in
          {
            path = shared "path";
            interval = shared "interval";
            token = shared "token";
            targets = lib.sort (a: b: a.host < b.host) offers;
          }
        ) (lib.groupBy (target: target.job) mine);

        # Jobs that want a bearer token, and the secret holding it.
        tokens = lib.filterAttrs (_: token: token != null) (lib.mapAttrs (_: job: job.token) jobs);

        # Alloy writes strings as JSON does.
        string = builtins.toJSON;

        # Alloy names a block by an identifier, which a job needn't be.
        label = lib.replaceStrings [ "-" ] [ "_" ];

        target =
          offer:
          let
            address = if offer.address == null then "localhost" else offer.address;
          in
          ''{"__address__" = ${string "${address}:${toString offer.port}"}, "instance" = ${string offer.host}}'';

        scrape =
          job: settings:
          let
            arguments = {
              job_name = string job;
              metrics_path = string settings.path;
              scrape_interval = string (if settings.interval == null then interval else settings.interval);
              scrape_timeout = string timeout;
              targets = "[${lib.concatMapStringsSep ", " target settings.targets}]";
              forward_to = "[prometheus.remote_write.ingest.receiver]";
            }
            // lib.optionalAttrs (settings.token != null) {
              bearer_token_file = string "/run/credentials/alloy.service/${job}";
            };
          in
          ''
            prometheus.scrape ${string (label job)} {
            ${lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value: "  ${name} = ${value}") arguments)}
            }
          '';
      in
      [
        (test.vm ./vm.test.nix)

        # A machine that is down fails no scrape: nothing arrives to say
        # so. What it scraped while only cut off arrives later, and by
        # then this has been said.
        (metrics.alert {
          name = "metrics-silent";
          expr = ''absent_over_time(up{instance="${name}"}[10m])'';
          summary = "No metrics from ${name} in ten minutes";
        })

        (nixos.module (
          { config, ... }:

          lib.mkIf (server != null) {
            services.alloy = {
              enable = true;

              # Alloy reports usage to Grafana unless told not to.
              extraFlags = [ "--disable-reporting" ];
            };

            environment.etc = lib.listToAttrs (
              map (pipeline: lib.nameValuePair "alloy/${pipeline.name}.alloy" { text = pipeline.config; }) (
                pipelines
                ++ [
                  {
                    name = "metrics";

                    config = ''
                      prometheus.remote_write "ingest" {
                        endpoint {
                          url = ${string "http://${server.host}:${toString server.port}${monitoring.vars.write}"}
                        }

                        // What couldn't be sent waits here, on disk.
                        wal {
                          max_keepalive_time = ${string buffer}
                        }
                      }

                      ${lib.concatStringsSep "\n" (lib.mapAttrsToList scrape jobs)}
                    '';
                  }
                ]
              )
            );

            systemd.services.alloy.serviceConfig.LoadCredential = lib.mapAttrsToList (
              job: secret: "${job}:${config.age.secrets.${secret}.path}"
            ) tokens;
          }
        ))
      ];
  };
}
