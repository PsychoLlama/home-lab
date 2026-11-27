# Turns a machine into the lab's router: gateway, DHCP, DNS, service
# discovery, and the controller for the access point.
#
# The network interfaces MUST exist under the names in `interfaces`. Name
# them with udev on the host before adopting this.
{
  lib,
  units,
  self,
  module,
  ...
}:

let
  inherit (units.platform)
    datacenter
    host
    ingress
    nixos
    prometheus
    ;
  inherit (units.services) vpn;

  inherit (units.services)
    dhcp
    discovery
    dns
    gateway
    unifi
    ;

  tag = "router";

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
in

{
  values = { inherit interfaces wan; };

  # What the router offers the rest of the lab. Kept apart from the
  # component below, which reads what the lab offers it: one component
  # doing both would make every channel here depend on every channel there.
  offers = module.component "offers" {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    config =
      { zone, name }:
      [
        (vpn.tag tag)

        (ingress.private {
          name = "unifi.${zone.domain}";
          backend = "${name}:${toString unifi.values.port}";
          inherit tag;
          tls-verify = false;

          # UniFi checks Origin/Referer against its local address.
          strip-origin = true;
        })

        (prometheus.target {
          job = "coredns";
          host = name;
          port = dns.values.metrics-port;
          inherit tag;
        })

        (prometheus.target {
          job = "kea";
          host = name;
          port = dhcp.values.metrics-port;
          inherit tag;
        })

        (prometheus.target {
          job = "etcd";
          host = name;
          inherit (discovery.values) port;
          inherit tag;
        })
      ];
  };

  main = module.component "main" {
    uses = {
      nameservers = dns.nameserver;
    };

    config =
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
              pkgs.unstable.bottom # System load observer
              pkgs.unstable.conntrack-tools # Inspect active connection states
              pkgs.unstable.doggo # DNS testing
              pkgs.unstable.tcpdump # Inspect traffic (used with Wireshark)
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

            networking = {
              # Don't use DNS servers advertised by the ISP.
              inherit nameservers;

              # Seriously, don't use DNS servers advertised by the ISP.
              # `resolv.conf` hook tries to insert them despite static nameservers.
              dhcpcd.extraConfig = "nohook resolv.conf";
            };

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

  unit = module.group "unit" {
    config = [
      (gateway.unit { inherit interfaces wan; })

      # Powers host and service discovery.
      (discovery.unit {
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
        metrics = true;
        hosts = pkgs: "${pkgs.unstable.stevenblack-blocklist}/hosts";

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
      (unifi.unit {
        network = "home";
        interface = interfaces.home;
        tailscale-address = "100.65.115.63";
      })

      self.offers
      self.main
    ];
  };
}
