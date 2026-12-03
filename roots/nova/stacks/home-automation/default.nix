# Home Assistant.
{
  host,
  platform,
  self,
  define,
  ...
}:

let
  home-automation = self;
  inherit (platform)
    datacenter
    ingress
    metrics
    secrets
    ;
  inherit (host) nixos;
  inherit (platform.services) logs proxy vpn;
  inherit (home-automation.vars) port token;
in

{
  vars = {
    port = 8123;

    # The name the token its metrics are scraped with is decrypted under.
    token = "ha-prometheus-token";
  };

  main = define.component {
    uses = {
      inherit (datacenter) zone timezone;
      inherit (host) name;
    };

    provides =
      {
        zone,
        timezone,
        name,
      }:
      let
        # The name it is served under.
        address = "home.${zone.domain}";
      in
      [
        (vpn.tag "home-automation")

        # It posts what it has to say to ntfy, at the proxy.
        (vpn.server.grant {
          from.role = "home-automation";
          to.role = "ingress";
          ports = [ proxy.vars.port ];
        })

        (ingress.private {
          name = address;
          backend = {
            host = name;
            inherit port;
          };
        })

        # Webhook IDs are the secret, not the endpoint. IDs are random UUIDs
        # stored in Home Assistant, not this repo.
        (ingress.public {
          name = address;
          path = "/api/webhook/[^/]+";
          backend = {
            host = name;
            inherit port;
          };
        })

        # A date, a time, how severe, the thread, and what part of it
        # is talking. A traceback's lines have none of that.
        (logs.parse {
          unit = "home-assistant.service";
          format = "regex";
          pattern = "^\\S+ \\S+ (?P<level>[A-Z]+) \\(\\w+\\) \\[(?P<logger>[^\\]]+)\\]";

          fields = {
            level = "level";
            logger = "logger";
          };
        })

        (metrics.scrape {
          job = "home-assistant";
          path = "/api/prometheus";
          host = name;
          inherit port token;
        })

        (nixos.module (
          { config, ... }:
          {
            # mDNS client for device discovery (works with router's Avahi reflector)
            services.avahi = {
              enable = true;
              nssmdns4 = true;
              openFirewall = true;
            };

            services.home-assistant = {
              enable = true;

              extraComponents = [
                # Discovery protocols
                "zeroconf"
                "ssdp"
                "upnp"

                # User's devices
                "hue"
                "cast" # Also covers Google Home speakers
                # "xbox" - disabled due to insecure ecdsa dependency (CVE-2024-23342)
                "withings"
                "spotify"

                # Services
                "ntfy"
                "prometheus"
                "webhook"

                # OAuth support
                "application_credentials"

                # Useful defaults
                "met"
              ];

              config = {
                # Disable hardware integrations (no USB/Bluetooth on this host)
                usb = { };
                bluetooth = { };

                homeassistant = {
                  name = "Home";
                  unit_system = "us_customary";
                  time_zone = timezone;
                  external_url = "https://${address}";
                  internal_url = "http://localhost:${toString port}";
                };

                # Trust the reverse proxy, which arrives from the tailnet.
                http = {
                  use_x_forwarded_for = true;
                  trusted_proxies = vpn.vars.networks;
                };

                # Enable UI-based configuration
                config = { };
                frontend = { };
                api = { };
                mobile_app = { };
                # Storage (UI-managed) dashboards are Home Assistant's default; the
                # legacy top-level `lovelace.mode` was deprecated in 26.05 ahead of
                # its removal in HA 2026.8, so we no longer set it explicitly.

                # Discovery
                zeroconf = { };
                ssdp = { };

                # Automation framework (UI-managed via storage). The files
                # are created below: Home Assistant won't start without them.
                automation = "!include automations.yaml";
                script = "!include scripts.yaml";
                scene = "!include scenes.yaml";

                # Expose metrics to Prometheus
                prometheus = { };
              };
            };

            # Home Assistant writes these from the UI, and refuses to start
            # until they exist.
            systemd.services.home-assistant.preStart = ''
              for file in automations.yaml scripts.yaml scenes.yaml; do
                [ -e "${config.services.home-assistant.configDir}/$file" ] \
                  || touch "${config.services.home-assistant.configDir}/$file"
              done
            '';
          }
        ))
      ];
  };

  unit = define.group {
    includes = [
      # Home Assistant long-lived access token, for scraping it.
      # Create at: HA Profile → Long-Lived Access Tokens
      (secrets.use {
        name = token;
        file = ./ha-prometheus-token.age;
      })

      home-automation.main
    ];
  };
}
