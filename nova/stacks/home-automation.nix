# Home Assistant.
{ platform, define, ... }:

let
  inherit (platform)
    datacenter
    host
    ingress
    metrics
    nixos
    ;
  inherit (platform.services) vpn;

  tag = "home-automation";
  port = 8123;
in

{
  unit = define.unit {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      let
        # The name it is served under.
        address = "home.${zone.domain}";
      in
      [
        (vpn.tag tag)

        (ingress.private {
          name = address;
          backend = {
            host = name;
            inherit port;
          };
          inherit tag;
        })

        # Webhook IDs are the secret, not the endpoint. IDs are random UUIDs
        # stored in Home Assistant, not this repo.
        #
        # Routes through the reverse proxy for access logging and consistent
        # TLS termination. Resolves via Tailscale split-horizon DNS.
        (ingress.public {
          name = "home";
          service = "https://${address}";
          path = "/api/webhook/.*";
        })

        (metrics.scrape {
          job = "home-assistant";
          path = "/api/prometheus";
          host = name;
          inherit port tag;
        })

        (nixos.module {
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
                time_zone = "America/New_York";
                external_url = "https://${address}";
                internal_url = "http://localhost:8123";
              };

              # Trust reverse proxy (Tailscale CGNAT range)
              http = {
                use_x_forwarded_for = true;
                trusted_proxies = [ "100.64.0.0/10" ];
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

              # Automation framework (UI-managed via storage)
              # NOTE: These files must exist in /var/lib/hass/ on first deploy:
              #   touch automations.yaml scripts.yaml scenes.yaml
              automation = "!include automations.yaml";
              script = "!include scripts.yaml";
              scene = "!include scenes.yaml";

              # Expose metrics to Prometheus
              prometheus = { };
            };
          };
        })
      ];
  };
}
