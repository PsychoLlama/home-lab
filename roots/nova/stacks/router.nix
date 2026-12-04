# Turns a machine into the lab's router: gateway, DHCP, DNS, and the
# controller for the access point.
#
# The network interfaces MUST exist under the names in `interfaces`. Name
# them with udev on the host before adopting this.
{
  lib,
  host,
  platform,
  root,
  self,
  define,
  ...
}:

let
  router = self;
  inherit (platform)
    datacenter
    firewall
    ingress
    ;
  inherit (host) nixos;
  inherit (platform.pkgs) stable;
  inherit (platform.services) vpn;

  inherit (platform.services)
    dhcp
    dns
    gateway
    wifi
    ;

  inherit (router.vars) interfaces wan discoverable;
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

    # The interfaces mDNS is carried between.
    discoverable = [
      interfaces.home
      interfaces.datacenter
      interfaces.iot
    ];
  };

  # What the router offers the rest of the lab. Kept apart from the
  # component below, which reads what the lab offers it: one component
  # doing both would make every channel here depend on every channel there.
  offers = define.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (vpn.tag "router")

        # Everyone asks the router for the lab's names.
        (vpn.server.grant {
          from.everyone = true;
          to.role = "router";
          ports = [ 53 ];
        })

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

  main = define.component {
    uses = {
      nameservers = dns.nameserver;
    };

    provides =
      { nameservers }:
      [
        # mDNS. Although not technically part of the home lab, this is
        # still my home router and some networking requirements are bound
        # to bleed over.
        (firewall.udp {
          port = 5353;
          interfaces = discoverable;
        })

        (nixos.module (
          { pkgs, ... }:

          {
            environment.systemPackages = [
              pkgs.bottom # System load observer
              pkgs.conntrack-tools # Inspect active connection states
              pkgs.doggo # DNS testing
              pkgs.tcpdump # Inspect traffic (used with Wireshark)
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

            # Bridge mDNS between the networks that reach each other, so
            # what is on one can be found from another.
            services.avahi = {
              enable = true;
              openFirewall = false;
              nssmdns4 = true;

              settings = {
                reflector.enable-reflector = true;
                server.allow-interfaces = discoverable;
              };
            };

            # Don't use DNS servers advertised by the ISP.
            networking = { inherit nameservers; };
          }
        ))
      ];
  };

  # Ads and trackers, answered with nothing.
  blocklist = define.component {
    uses = { inherit stable; };
    provides = { stable }: [ (dns.hosts "${stable.stevenblack-blocklist}/hosts") ];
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

          # Home Assistant drives what is on it, and monitoring scrapes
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

      (dhcp.unit {
        inherit interfaces;
        metrics = true;
      })

      (dns.unit {
        interfaces = lib.attrValues interfaces ++ [ "tailscale0" ];
        clients = vpn.vars.networks;
        metrics = true;
        forward = [
          # Names on the tailnet, which split-horizon CNAMEs lead to.
          {
            zone = root.vars.tailnet;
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
        tailnet-address = root.stacks.tailnet.vars.router;
      })

      router.offers
      router.main
    ];
  };
}
