# Prometheus and Grafana. Prometheus scrapes whatever the lab's machines
# say can be scraped, and keeps it on a volume the host provides.
{
  lib,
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
    host
    ingress
    metrics
    nixos
    secrets
    ;
  inherit (platform.services) volumes vpn;
  inherit (observability.vars) ports;

  # Where Prometheus keeps its history: the mount of an encrypted volume.
  # Prometheus runs only while it is mounted.
  data-dir = t.str;
in

{
  vars.ports = {
    grafana = 3000;
    prometheus = 9090;
  };

  # Offered apart from the component below, which reads what the lab
  # offers Prometheus.
  offers = define.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (vpn.tag "monitoring")

        (ingress.private {
          name = "grafana.${zone.domain}";
          backend = {
            host = name;
            port = ports.grafana;
          };
        })
      ];
  };

  main = define.component (input: {
    type = { inherit data-dir; };

    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      targets = metrics.scrape;
    };

    provides =
      {
        zone,
        name,
        targets,
      }:
      let
        # A scrape job for each one stated, holding every machine that
        # offers it, by name.
        jobs = lib.mapAttrs (
          job: offers:
          let
            paths = lib.unique (map (target: target.path) offers);
          in
          {
            job_name = job;

            metrics_path =
              if lib.length paths == 1 then
                lib.head paths
              else
                throw "observability: job `${job}` is served at several paths: ${lib.concatStringsSep ", " paths}";

            static_configs = map (target: {
              targets = [
                "${if target.address == null then target.host else target.address}:${toString target.port}"
              ];
              labels.instance = target.host;
            }) (lib.sort (a: b: a.host < b.host) offers);
          }
        ) (lib.groupBy (target: target.job) targets);

        # What this lab wants of a job, beyond where it is.
        tuned =
          overrides:
          let
            unknown = lib.attrNames (lib.removeAttrs overrides (lib.attrNames jobs));
          in
          lib.throwIf (unknown != [ ])
            "observability: nothing offers the job ${lib.concatStringsSep ", " unknown}"
            (lib.attrValues (lib.recursiveUpdate jobs overrides));
      in
      [
        (nixos.module (volumes.lib.bind input.data-dir { services = [ "prometheus" ]; }))

        (nixos.module (
          { config, ... }:

          {
            # The module only keeps data under `/var/lib`, so the volume
            # is put there for it.
            systemd.services.prometheus.serviceConfig.BindPaths = [
              "${input.data-dir}:/var/lib/${config.services.prometheus.stateDir}"
            ];

            services = {
              prometheus = {
                enable = true;
                checkConfig = "syntax-only"; # Skip credential file checks (runtime paths)
                retentionTime = "1y";
                port = ports.prometheus;

                globalConfig = {
                  scrape_interval = "15s";
                  scrape_timeout = "10s";
                  evaluation_interval = "30s";
                };

                scrapeConfigs = [
                  {
                    job_name = "prometheus";
                    static_configs = [
                      {
                        targets = [ "localhost:${toString ports.prometheus}" ];
                        labels.instance = "prometheus";
                      }
                    ];
                  }
                ]
                ++ tuned {
                  home-assistant.authorization.credentials_file = config.age.secrets.ha-prometheus-token.path;
                  bme280.scrape_interval = "30s";
                };
              };

              grafana = {
                enable = true;

                settings = {
                  server = {
                    http_addr = "0.0.0.0";
                    http_port = ports.grafana;
                  };

                  # 26.05 removed the default; read it from the agenix secret.
                  security.secret_key = "$__file{${config.age.secrets.grafana-secret-key.path}}";
                };

                provision = {
                  enable = true;
                  datasources.settings.datasources = [
                    {
                      name = "Prometheus";
                      type = "prometheus";
                      access = "proxy";
                      url = "http://localhost:${toString ports.prometheus}";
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
    type = { inherit data-dir; };

    includes = [
      # Home Assistant long-lived access token for Prometheus scraping.
      # Create at: HA Profile → Long-Lived Access Tokens
      (secrets.use {
        name = "ha-prometheus-token";
        file = ./ha-prometheus-token.age;
        owner = "prometheus";
        group = "prometheus";
      })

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

      observability.offers
      (observability.main { inherit (input) data-dir; })
    ];
  });
}
