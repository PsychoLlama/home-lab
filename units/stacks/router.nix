# Turns a machine into the lab's router: gateway, DHCP, DNS, service
# discovery, and the controller for the access point.
#
# The network interfaces MUST exist under the names in `interfaces`. Name
# them with udev on the host before adopting this.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  inherit (units.platform)
    datacenter
    dns
    host
    ingress
    nixos
    prometheus
    ;
  inherit (units.services) vpn;

  t = rhizome.types;
  inherit (units.services) dhcp gateway;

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

rhizome.unit "router" (router: {
  inherit interfaces wan;

  # A DNS name for something that can't announce its own.
  host-record = rhizome.channel {
    level = datacenter.level;
    merge = rhizome.merge.list;
    optional = true;

    type = {
      name = t.str;
      address = t.str;
    };
  };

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

          suffixes = dns.lib.authoritative {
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
              interfaces = lib.attrValues interfaces ++ [ "tailscale0" ];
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

        # Where the discovery server below keeps host records, so DHCP
        # records its leases there: `/dns/city/selfhosted/nova/host`.
        (dhcp.discovery-prefix (
          "/"
          + lib.concatStringsSep "/" (
            lib.reverseList (lib.splitString "." "host.${zone.datacenter}.${zone.domain}.dns")
          )
        ))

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
          port = dhcp.metrics-port;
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
      records = router.host-record;
    };

    config =
      {
        zone,
        address,
        nameservers,
        records,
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

            lab.services = {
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
                }) records;

                allowInterfaces = [
                  interfaces.home
                  interfaces.datacenter
                ];
              };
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

  unit = [
    (gateway.unit { inherit interfaces wan; })

    (dhcp.unit {
      inherit interfaces;
      metrics = true;
    })

    router.dns
    router.offers
    router.main
  ];
})
