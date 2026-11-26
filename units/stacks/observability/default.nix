# Prometheus and Grafana. Prometheus scrapes whatever the lab's machines
# say can be scraped.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  inherit (units.platform)
    datacenter
    host
    ingress
    nixos
    prometheus
    secrets
    ;
  inherit (units.services) vpn;

  tag = "monitoring";
in

rhizome.unit "observability" (self: {
  # Offered apart from the component below, which reads what the lab
  # offers Prometheus.
  offers = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    config =
      { zone, name }:
      [
        (vpn.tag tag)

        (ingress.private {
          name = "grafana.${zone.domain}";
          backend = "${name}:3000";
          inherit tag;
        })
      ];
  };

  main = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      targets = prometheus.target;
    };

    config =
      {
        zone,
        name,
        targets,
      }:
      let
        # One entry per machine offering the job, by name.
        scrape =
          job:
          map (target: {
            targets = [ "${target.host}:${toString target.port}" ];
            labels.instance = target.host;
          }) (lib.sort (a: b: a.host < b.host) (lib.filter (target: target.job == job) targets));

        # ESPHome BME280 sensors. These aren't NixOS machines, so they're
        # listed by hand. Names come from their DHCP hostnames, resolved
        # through etcd/CoreDNS.
        bme280Hosts = [
          "esp-001" # Bedroom
          "esp-002" # Living room
        ];

        bme280Targets = map (sensor: {
          targets = [ "${sensor}.host.${zone.datacenter}.${zone.domain}:80" ];
          labels.instance = sensor;
        }) bme280Hosts;
      in
      [
        (nixos.module (
          { config, ... }:

          {

            # Home Assistant API token for Prometheus scraping
            age.secrets.ha-prometheus-token = {
              file = ./ha-prometheus-token.age;
              owner = "prometheus";
              group = "prometheus";
            };

            # Grafana secret key. NixOS 26.05 dropped the built-in default, so it
            # must be supplied explicitly via a file provider.
            age.secrets.grafana-secret-key = {
              file = ./grafana-secret-key.age;
              owner = "grafana";
              group = "grafana";
            };

            services = {
              prometheus = {
                enable = true;
                checkConfig = "syntax-only"; # Skip credential file checks (runtime paths)
                retentionTime = "1y";
                port = 9090;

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
                        targets = [ "localhost:9090" ];
                        labels.instance = "prometheus";
                      }
                    ];
                  }

                  {
                    job_name = "coredns";
                    static_configs = scrape "coredns";
                  }

                  {
                    job_name = "node";
                    static_configs = scrape "node";
                  }

                  {
                    job_name = "home-assistant";
                    metrics_path = "/api/prometheus";
                    authorization.credentials_file = config.age.secrets.ha-prometheus-token.path;
                    static_configs = scrape "home-assistant";
                  }

                  {
                    job_name = "syncthing";
                    static_configs = scrape "syncthing";
                  }

                  {
                    job_name = "caddy";
                    static_configs = scrape "caddy";
                  }

                  {
                    job_name = "etcd";
                    static_configs = scrape "etcd";
                  }

                  {
                    job_name = "kea";
                    static_configs = scrape "kea";
                  }

                  {
                    job_name = "ntfy";
                    static_configs = scrape "ntfy";
                  }

                  {
                    job_name = "bme280";
                    scrape_interval = "30s";
                    static_configs = bme280Targets;
                  }
                ];
              };

              grafana = {
                enable = true;

                settings = {
                  server = {
                    http_addr = "0.0.0.0";
                    http_port = 3000;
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
                      url = "http://localhost:9090";
                    }
                  ];
                };
              };
            };
          }
        ))
      ];
  };

  unit = [
    # Home Assistant long-lived access token for Prometheus scraping.
    # Create at: HA Profile → Long-Lived Access Tokens
    (secrets.use { file = "units/stacks/observability/ha-prometheus-token.age"; })

    # Grafana secret key. Used to encrypt secrets stored in Grafana's database.
    # Generated by: `openssl rand -base64 32`
    (secrets.use { file = "units/stacks/observability/grafana-secret-key.age"; })

    self.offers
    self.main
  ];
})
