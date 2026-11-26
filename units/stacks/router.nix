# Turns a machine into the lab's router: gateway, DHCP, DNS, service
# discovery, and the controller for the access point.
#
# The network interface names MUST match the ones in `networks`. Name them
# with udev on the host before adopting this.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  inherit (units.platform)
    datacenter
    device
    dns
    host
    ingress
    nixos
    prometheus
    ;
  inherit (units.services) vpn;

  tag = "router";

  networks = {
    datacenter.interface = "lan"; # Dongle to ethernet switch
    home.interface = "wap"; # Dongle to WAP (no VLAN)
    iot.interface = "vlan-iot";
    work.interface = "vlan-work";
    guest.interface = "vlan-guest";
  };
in

rhizome.unit "router" (router: {
  # The DNS server stands apart from the rest: it reads the records other
  # machines publish, and the router reads the nameservers it offers.
  dns = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name address;
      records = dns.record;
    };

    config =
      {
        zone,
        name,
        address,
        records,
      }:
      let
        # Where service discovery keeps host records.
        discovered = "host.${zone.datacenter}.${zone.domain}";
      in
      [
        (dns.nameserver address)

        (dns.authority {
          host = name;

          suffixes = units.lib.dns.authoritative {
            discovery = [ discovered ];
            zones.${zone.domain} = records;
          };
        })

        (prometheus.target {
          job = "coredns";
          host = name;
          port = 9153;
          inherit tag;
        })

        (nixos.module (
          { config, pkgs, ... }:

          let
            inherit (config.lab.services) discovery;
          in

          {
            lab.services.dns = {
              enable = true;
              interfaces = lib.mapAttrsToList (_: net: net.interface) networks ++ [ "tailscale0" ];
              server.id = config.networking.fqdn;
              hosts.file = "${pkgs.unstable.stevenblack-blocklist}/hosts";
              prometheus.enable = true;

              # Explicit CNAMEs for the names Caddy actually serves, collected
              # from every ingress node. A wildcard here would be simpler, but it
              # swallows the whole domain: any name not behind the reverse proxy
              # resolves to Caddy, which has neither a route nor a cert for it.
              zones.${zone.domain}.records = records;

              discovery = {
                enable = true;
                dns.prefix = "/${discovery.server.dns.prefix.name}";

                zones = [
                  "host.${discovery.server.dns.zone}"
                ];
              };

              forward = [
                # MagicDNS for Tailscale hostnames (used by split-horizon CNAMEs)
                {
                  zone = "ts.net";
                  method = "udp";
                  udp.ip = "100.100.100.100";
                }
                {
                  zone = ".";
                  tls = {
                    ip = "1.1.1.1";
                    servername = "cloudflare-dns.com";
                  };
                }
              ];
            };
          }
        ))
      ];
  };

  # What the router offers the rest of the lab. Kept apart from the
  # component below, which reads what the lab offers it: one component
  # doing both would make every channel here depend on every channel there.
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
          name = "unifi.${zone.domain}";
          backend = "${name}:8443";
          inherit tag;
          tls-verify = false;

          # UniFi checks Origin/Referer against its local address.
          strip-origin = true;
        })

        (prometheus.target {
          job = "kea";
          host = name;
          port = 9547;
          inherit tag;
        })

        (prometheus.target {
          job = "etcd";
          host = name;
          port = 2379;
          inherit tag;
        })
      ];
  };

  main = rhizome.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) address;
      nameservers = dns.nameserver;
      reservations = device.reservation;
      forwards = device.forward;
    };

    config =
      {
        zone,
        address,
        nameservers,
        reservations,
        forwards,
      }:
      [
        (nixos.module (
          {
            config,
            lib,
            pkgs,
            ...
          }:

          let
            inherit (config.lab.services.gateway.networks)
              home
              iot
              guest
              datacenter
              ;

            inherit (config.lab.services.gateway) wan;
            inherit (config.lab.services) discovery;

            json = pkgs.formats.json { };
          in

          {
            deployment.tags = [ "router" ];
            # UniFi Network Controller for managing the U6-Lite AP
            lab.services.unifi.enable = true;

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
                interface = home.interface;
              };

              vlan-work = {
                id = 20;
                interface = home.interface;
              };

              vlan-guest = {
                id = 30;
                interface = home.interface;
              };
            };

            # Bridge mDNS between my IoT, Guest, Home, and Datacenter LANs.
            services.avahi = {
              enable = true;
              reflector = true;
              openFirewall = false;
              nssmdns4 = true;
              allowInterfaces = [
                iot.interface
                home.interface
                guest.interface
                datacenter.interface
              ];
            };

            networking = {
              # Don't use DNS servers advertised by the ISP.
              inherit (config.lab.services.dhcp) nameservers;

              # Seriously, don't use DNS servers advertised by the ISP.
              # `resolv.conf` hook tries to insert them despite static nameservers.
              dhcpcd.extraConfig = "nohook resolv.conf";
            };

            lab.services = {
              gateway = {
                enable = true;
                wan.interface = "wan"; # Dongle to WAN
                networks = networks;
              };

              # Powers host and service discovery.
              discovery.server = {
                enable = true;
                dns.zone = "${zone.datacenter}.${zone.domain}";

                static-values = [
                  {
                    key = "${discovery.server.dns.prefix.host.key}/${config.networking.hostName}";
                    value = json.generate "host-record.json" {
                      host = address;
                      type = "A";
                    };
                  }
                ]
                ++ map (device: {
                  key = "${discovery.server.dns.prefix.host.key}/${device.name}";
                  value = json.generate "${device.name}-record.json" {
                    host = device.address;
                    type = "A";
                  };
                }) (lib.filter (device: device.publish) reservations);

                allowInterfaces = [
                  home.interface
                  datacenter.interface
                ];
              };

              dhcp = {
                enable = true;
                prometheus.enable = true;
                networks = networks;

                discovery = {
                  enable = true;
                  dns.prefix = discovery.server.dns.prefix.host.key;
                };

                # NOTE: DNS IP address may be in a different subnet. This still
                # depends on the gateway to forward traffic.
                inherit nameservers;

                reservations = map (device: {
                  type = "hw-address";
                  id = device.mac;
                  ip-address = device.address;
                }) reservations;
              };

            };

            # Although not technically part of the home lab, this is still my home
            # router and some networking requirements are bound to bleed over.
            networking = {
              # What devices ask to have opened to the internet.
              nat.forwardPorts = lib.concatMap (
                forward:
                lib.concatLists (
                  lib.mapAttrsToList (
                    proto:
                    map (port: {
                      inherit proto;
                      sourcePort = port;
                      destination = "${forward.address}:${toString port}";
                    })
                  ) { inherit (forward) tcp udp; }
                )
              ) forwards;

              firewall.interfaces =
                let
                  mdns = [ 5353 ];
                in
                {
                  # Allow IoT devices to be discoverable from the Home LAN.
                  ${iot.interface}.allowedUDPPorts = mdns;
                  ${home.interface}.allowedUDPPorts = mdns;

                  ${wan.interface} = {
                    allowedUDPPorts = lib.concatMap (forward: forward.udp) forwards;
                    allowedTCPPorts = lib.concatMap (forward: forward.tcp) forwards;
                  };
                };
            };
          }
        ))
      ];
  };

  unit = [
    router.dns
    router.offers
    router.main
  ];
})
