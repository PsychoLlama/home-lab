# Turns a machine into the lab's router: gateway, DHCP, DNS, service
# discovery, and the controller for the access point.
#
# The network interfaces MUST exist under the names in `interfaces`. Name
# them with udev on the host before adopting this.
{
  lib,
  nixpkgs,
  platform,
  self,
  define,
  ...
}:

let
  router = self;
  inherit (platform)
    datacenter
    host
    ingress
    nixos
    ;
  inherit (platform.services) vpn;

  inherit (platform.services)
    dhcp
    discovery
    dns
    gateway
    wifi
    ;

  inherit (router.vars) interfaces wan;
in

{
  vars = {
    # The interface each network is on, by network name. They MUST exist
    # under these names: name them with udev on the host.
    interfaces = {
      datacenter = "lan"; # Dongle to ethernet switch
      home = "wap"; # Dongle to WAP (no VLAN)
      iot = "vlan-iot";
      work = "vlan-work";
      guest = "vlan-guest";
    };

    wan = "wan"; # Dongle to WAN
  };

  # What the router offers the rest of the lab. Kept apart from the
  # component below, which reads what the lab offers it: one component
  # doing both would make every channel here depend on every channel there.
  offers = define.unit {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (vpn.tag "router")

        (ingress.private {
          name = "unifi.${zone.domain}";
          backend = {
            host = name;
            inherit (wifi.vars) port;
          };
          tls-verify = false;

          # UniFi checks Origin/Referer against its local address.
          strip-origin = true;
        })
      ];
  };

  main = define.unit {
    uses = {
      nameservers = dns.nameserver;
    };

    provides =
      { nameservers }:
      [
        (nixos.module (
          {
            config,
            lib,
            pkgs,
            ...
          }:

          {
            deployment.tags = [ "router" ];

            environment.systemPackages = [
              pkgs.bottom # System load observer
              pkgs.conntrack-tools # Inspect active connection states
              pkgs.doggo # DNS testing
              pkgs.tcpdump # Inspect traffic (used with Wireshark)
              config.services.etcd.package # For probing dynamic DNS records
            ];

            # VLANs are sent by the WAP (a UniFi U6 Lite).
            networking.vlans = {
              vlan-iot = {
                id = 10;
                interface = interfaces.home;
              };

              vlan-work = {
                id = 20;
                interface = interfaces.home;
              };

              vlan-guest = {
                id = 30;
                interface = interfaces.home;
              };
            };

            # Bridge mDNS between my IoT, Guest, Home, and Datacenter LANs.
            services.avahi = {
              enable = true;
              reflector = true;
              openFirewall = false;
              nssmdns4 = true;
              allowInterfaces = [
                interfaces.iot
                interfaces.home
                interfaces.guest
                interfaces.datacenter
              ];
            };

            # Don't use DNS servers advertised by the ISP.
            networking = { inherit nameservers; };

            # Although not technically part of the home lab, this is still my home
            # router and some networking requirements are bound to bleed over.
            networking = {
              firewall.interfaces =
                let
                  mdns = [ 5353 ];
                in
                {
                  # Allow IoT devices to be discoverable from the Home LAN.
                  ${interfaces.iot}.allowedUDPPorts = mdns;
                  ${interfaces.home}.allowedUDPPorts = mdns;
                };
            };
          }
        ))
      ];
  };

  # Ads and trackers, answered with nothing.
  blocklist = define.unit {
    uses = { inherit (nixpkgs) pkgs; };
    provides = { pkgs }: [ (dns.hosts "${pkgs.stevenblack-blocklist}/hosts") ];
  };

  unit = define.group {
    includes = [
      router.blocklist

      (gateway.unit {
        inherit interfaces wan;
        advertise-dns = true;

        reach = {
          # Mine: my own devices, and where I run the lab from.
          home = [
            "datacenter"
            "iot"
            "work"
            "guest"
          ];

          # Home Assistant drives what is on it, and Prometheus scrapes
          # the sensors.
          datacenter = [ "iot" ];

          # `iot`, `work` and `guest` reach the internet and nothing here.
          # Work laptops scan whatever they can see, and guests are
          # whoever asked for the password.
        };

        # The datacenter too: plugging into the switch is the way back in
        # when Wi-Fi and the tailnet are both down.
        ssh = [
          "home"
          "datacenter"
        ];
      })

      # Powers host and service discovery.
      (discovery.unit {
        metrics = true;

        interfaces = [
          interfaces.home
          interfaces.datacenter
        ];
      })

      (dhcp.unit {
        inherit interfaces;
        metrics = true;
      })

      (dns.unit {
        interfaces = lib.attrValues interfaces ++ [ "tailscale0" ];
        clients = vpn.vars.networks;
        metrics = true;
        forward = [
          # MagicDNS for Tailscale hostnames (used by split-horizon CNAMEs)
          {
            zone = "ts.net";
            method = "udp";
            ip = "100.100.100.100";
          }
          {
            zone = ".";
            ip = "1.1.1.1";
            servername = "cloudflare-dns.com";
          }
        ];
      })

      # For managing the U6-Lite access point.
      (wifi.unit {
        network = "home";
        interface = interfaces.home;
        tailscale-address = "100.65.115.63";
      })

      router.offers
      router.main
    ];
  };
}
