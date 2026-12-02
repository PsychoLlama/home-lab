# A gateway and firewall between the datacenter's networks and the
# internet.
#
# IPv4 is translated: the networks share the one address the ISP leases.
#
# IPv6 is routed. The ISP delegates a prefix, each network gets the /64 of
# it that its `subnet-id` names, and devices pick their own addresses from
# what the gateway advertises. Those addresses are public, so the firewall
# is all that stands between a device and the internet: nothing comes in
# that was not asked for.
#
# The networks are kept apart. Each reaches the internet, and another
# network only when `reach` says so.
{
  lib,
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  gateway = self;
  inherit (root)
    datacenter
    firewall
    metrics
    test
    ;
  inherit (host) nixos;
  inherit (root.services) host-metrics;
  inherit (gateway.vars) prefix-length;
in

{
  # How large an IPv6 prefix to ask the ISP for. It is only a request.
  # The ISP delegates what it likes, and networks get their /64 in
  # order of `subnet-id` until it runs out. The rest stay on IPv4.
  vars.prefix-length = 56;

  # Ports opened to the internet and sent to one device.
  #
  # Over IPv6 they are open to every network here as well, whatever
  # `reach` says: what anyone in the world may ask for, a guest may. It is
  # also how a device at home reaches one by its public name. IPv4 has no
  # such way in from inside, since the name leads to the WAN address.
  port-forward = define.collection {
    scope = datacenter.scope;

    type = {
      # Where IPv4 sends them.
      address = t.str;

      # Who IPv6 lets them through to. The device chooses its own
      # addresses and changes them at will, so it is known by its MAC
      # address instead.
      mac = t.str;

      tcp = t.default (t.list t.int) [ ];
      udp = t.default (t.list t.int) [ ];
    };
  };

  unit = define.component (input: {
    type = {
      # The interface facing the internet.
      wan = t.str;

      # The interface each network is routed on, by network name.
      interfaces = t.attrs-of t.str;

      # The networks each network may open connections to, by name. The
      # answers come back, and nothing else does: a network left out
      # reaches the internet and no other network.
      reach = t.default (t.attrs-of (t.list t.str)) { };

      # The networks this machine accepts SSH from.
      ssh = t.default (t.list t.str) [ ];

      # Advertise this machine as the DNS server of its networks over
      # IPv6. DHCP does the same for IPv4, from `dns.nameserver`.
      advertise-dns = t.default t.bool false;
    };

    uses = {
      inherit (datacenter) networks;
      forwards = gateway.port-forward;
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

        # The interface of a network named by `reach` or `ssh`.
        interface =
          name:
          (routed.${name} or (throw "gateway: `${name}` is not a network this gateway routes")).interface;

        # Each forward with the name of the nftables set holding the IPv6
        # addresses its device was last seen using.
        pinholes = lib.imap0 (
          index: forward: forward // { set = "port-forward-${toString index}"; }
        ) forwards;

        # Ports as the elements of an nftables set of `protocol . port`.
        ports =
          forward:
          lib.concatStringsSep ", " (
            map (port: "tcp . ${toString port}") forward.tcp ++ map (port: "udp . ${toString port}") forward.udp
          );

        # Interface names, as the elements of an nftables set.
        quoted = lib.concatMapStringsSep ", " (name: ''"${name}"'');
      in
      [
        (test.vm ./vm.test.nix)

        (firewall.tcp {
          port = 22;
          interfaces = map interface input.ssh;
        })

        (nixos.module {
          networking = {
            useDHCP = false;
            useNetworkd = true;

            # Nothing is forwarded unless a rule below says so. The NAT
            # module allows the networks out and port forwards in.
            nftables.enable = true;
            firewall.filterForward = true;

            # Networks reach each other only as `reach` allows.
            firewall.extraForwardRules = lib.concatStrings (
              lib.mapAttrsToList (
                from: to:
                lib.optionalString (to != [ ]) ''
                  iifname "${interface from}" oifname { ${quoted (map interface to)} } accept comment "from ${from}"
                ''
              ) input.reach
            );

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

                  # A router answers at one address. The kernel would add
                  # a second, rotating one, as it does for a laptop.
                  tempAddress = "disabled";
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

        # What the ISP delegated is only known once it has. A machine
        # with `host-metrics` serves it, and the networks beyond a short
        # prefix do without until someone is told.
        (metrics.alert {
          name = "prefix-too-short";
          expr = "gateway_delegated_prefix_length > ${toString prefix-length}";
          "for" = "15m";
          summary = "The ISP delegated a /{{ $value }}, not the /${toString prefix-length} asked for";
        })

        (nixos.module (
          { config, pkgs, ... }:
          {
            systemd.services.delegated-prefix-metric = {
              description = "Metric of the IPv6 prefix the ISP delegated";
              startAt = "*:0/5";

              path = [
                config.systemd.package
                pkgs.jq
              ];

              # Nothing is written without a prefix. The file is moved in
              # whole: the exporter reads it whenever it is asked.
              script = ''
                mkdir --parents ${host-metrics.vars.textfiles}
                cd ${host-metrics.vars.textfiles}

                networkctl status ${input.wan} --json=short \
                  | jq --raw-output '
                      [.DHCPv6Client.Prefixes[]?.PrefixLength] | min // empty
                      | "gateway_delegated_prefix_length \(.)"
                    ' > gateway.partial

                mv gateway.partial gateway.prom
              '';

              serviceConfig.Type = "oneshot";
            };
          }
        ))

        # IPv6.
        (nixos.module {
          boot.kernel.sysctl."net.ipv6.conf.all.forwarding" = 1;

          systemd.network.networks = lib.mkMerge [
            { "40-${input.wan}".dhcpV6Config.PrefixDelegationHint = "::/${toString prefix-length}"; }

            (lib.mapAttrs' (
              _: network:
              lib.nameValuePair "40-${network.interface}" {
                networkConfig = {
                  DHCPPrefixDelegation = true;
                  IPv6SendRA = true;
                };

                dhcpPrefixDelegationConfig = {
                  UplinkInterface = input.wan;

                  # networkd reads it as hexadecimal.
                  SubnetId = lib.toLower (lib.toHexString network.ipv6.subnet-id);

                  # The gateway is the first address of each network, as
                  # it tends to be in IPv4.
                  Token = "::1";
                };

                # The delegated prefix may change, so the one address sure
                # to stay is the link-local one.
                ipv6SendRAConfig = {
                  EmitDNS = input.advertise-dns;
                  DNS = lib.mkIf input.advertise-dns "_link_local";
                };
              }
            ) routed)
          ];

          # A device's addresses are learned from what it sends. Every
          # packet it forwards through here records the source address, so
          # by the time anyone outside knows an address to answer, it is
          # already in the set. Entries are forgotten a day after the
          # device last used them.
          #
          # This sits in the firewall's table, in a chain that runs ahead of
          # its rules, because a set can only be read from the table that
          # holds it.
          networking.nftables.tables.nixos-fw.content = lib.mkBefore ''
            ${lib.concatMapStrings (forward: ''
              set ${forward.set} {
                type ipv6_addr
                flags dynamic, timeout
                timeout 1d
                size 64
              }
            '') pinholes}

            chain forward-early {
              type filter hook forward priority filter - 10; policy accept;

              # Most of a delegated prefix is assigned to no network. A
              # packet for that part has nowhere to go but back to the
              # ISP, which returns it, until its hop limit runs out.
              # networkd installs a route that stops this and loses it on
              # reload, and the firewall lets ICMPv6 through. Anyone could
              # have every ping answered by dozens of packets on the WAN.
              iifname "${input.wan}" oifname "${input.wan}" counter drop comment "back the way it came"

              ${lib.concatMapStrings (forward: ''
                iifname != "${input.wan}" ether saddr ${forward.mac} ip6 saddr 2000::/3 update @${forward.set} { ip6 saddr }
              '') pinholes}
            }
          '';

          networking.firewall.extraForwardRules = lib.concatMapStrings (forward: ''
            ip6 daddr @${forward.set} meta l4proto . th dport { ${ports forward} } accept comment "port forward"
          '') pinholes;
        })
      ];
  });
}
