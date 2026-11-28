# A NAT gateway and firewall between the datacenter's networks and the
# internet.
{
  lib,
  types,
  units,
  self,
  define,
  ...
}:

let
  t = types;
  inherit (units.platform) datacenter nixos;
in

{
  # Ports opened to the internet and sent to one address.
  port-forward = define.collection {
    scope = datacenter.scope;
    allow-unread = true;

    type = {
      address = t.str;
      tcp = t.default (t.list t.int) [ ];
      udp = t.default (t.list t.int) [ ];
    };
  };

  unit = define.unit (input: {
    type = {
      # The interface facing the internet.
      wan = t.str;

      # The interface each network is routed on, by network name.
      interfaces = t.attrs-of t.str;
    };

    uses = {
      inherit (datacenter) networks;
      forwards = self.port-forward;
    };

    provides =
      { networks, forwards }:
      let
        routed = lib.mapAttrs (
          name: interface:
          (networks.${name} or (throw "gateway: `${name}` is not a network in this datacenter"))
          // {
            inherit interface;
          }
        ) input.interfaces;

        lans = lib.mapAttrsToList (_: network: network.interface) routed;

        # Interface names, as the elements of an nftables set.
        quoted = lib.concatMapStringsSep ", " (name: ''"${name}"'');
      in
      [
        (nixos.module {
          networking = {
            useDHCP = false;
            useNetworkd = true;

            # Nothing is forwarded unless a rule below says so. The NAT
            # module allows the networks out and port forwards in.
            nftables.enable = true;

            # Reload only the tables written here. Machines with an old
            # `stateVersion` default to flushing everything, which takes
            # the rules of Tailscale and of containers with it.
            nftables.flushRuleset = false;
            firewall.filterForward = true;

            # Networks reach each other freely.
            firewall.extraForwardRules = ''
              iifname { ${quoted lans} } oifname { ${quoted lans} } accept comment "between networks"
            '';

            interfaces = lib.mkMerge [
              {
                # Get a public IP from the WAN link, presumably an ISP.
                ${input.wan}.useDHCP = lib.mkDefault true;
              }

              # Statically assign the gateway IP to all managed LAN interfaces.
              (lib.mapAttrs' (_: network: {
                name = network.interface;
                value = {
                  useDHCP = false;
                  ipv4.addresses = [
                    {
                      address = network.gateway;
                      prefixLength = network.subnet.prefix-length;
                    }
                  ];
                };
              }) routed)
            ];

            nat = {
              enable = true;
              externalInterface = input.wan;
              internalInterfaces = lans;

              internalIPs = lib.mapAttrsToList (
                _: network: "${network.gateway}/${toString network.subnet.prefix-length}"
              ) routed;

              forwardPorts = lib.concatMap (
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
            };

            # Expose SSH to all LAN interfaces.
            firewall.interfaces = lib.genAttrs lans (_: {
              allowedTCPPorts = [ 22 ];
            });
          };

          # networkd brings systemd-resolved along by default. Nothing here
          # asked for a different resolver.
          services.resolved.enable = false;

          # What NixOS derives from `networking.interfaces` is named
          # `40-<interface>`. These add to it.
          systemd.network.networks = lib.mkMerge [
            {
              "40-${input.wan}" = {
                # Whether the ISP answers says nothing about whether this
                # machine is up. What runs here serves the networks, and
                # must start without the internet.
                linkConfig.RequiredForOnline = "no";

                # Forwarding IPv6 turns this off unless asked for.
                networkConfig.IPv6AcceptRA = true;

                dhcpV4Config = {
                  # Identify by MAC address alone, as most routers do. An ISP
                  # that pins a lease to the identifier keeps handing out
                  # the same one.
                  ClientIdentifier = "mac";
                  UseDNS = false;
                };

                dhcpV6Config.UseDNS = false;
                ipv6AcceptRAConfig.UseDNS = false;
              };
            }

            (lib.genAttrs' lans (
              interface:
              lib.nameValuePair "40-${interface}" {
                # The address is this machine's whether or not anything is
                # plugged in, and what listens on it starts either way.
                networkConfig.ConfigureWithoutCarrier = true;
                linkConfig.RequiredForOnline = "no-carrier";

                # This is the router here. Nobody else's word counts.
                networkConfig.IPv6AcceptRA = false;
              }
            ))
          ];

          # SSH should not be accessible from the open internet.
          services.openssh.openFirewall = lib.mkDefault false;

          # Enable strict reverse path filtering. This guards against some forms of
          # IP spoofing.
          boot.kernel.sysctl = lib.mkMerge [
            {
              # Enable for the WAN interface.
              "net.ipv4.conf.default.rp_filter" = lib.mkDefault 1;
              "net.ipv4.conf.${input.wan}.rp_filter" = lib.mkDefault 1;
            }

            # Enable for all LAN interfaces.
            (lib.mapAttrs' (_: network: {
              name = "net.ipv4.conf.${network.interface}.rp_filter";
              value = lib.mkDefault 1;
            }) routed)
          ];
        })
      ];
  });
}
