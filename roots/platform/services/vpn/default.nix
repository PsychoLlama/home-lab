# The tailnet. A machine joins as itself, with a key of its own, and says
# which roles it holds. `vpn.server` grants access by them.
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
  vpn = self;
  inherit (root) datacenter secrets;
  inherit (host) nixos;
  inherit (root.services.vpn) policy server;

  # The key the machine joins with, and is known by: the encrypted file.
  # It carries the machine's tag, so each machine has its own. Mint one on
  # the server's machine, and it never expires:
  #
  #   headscale preauthkeys create --reusable --expiration 876000h \
  #     --tags tag:host.<name>
  auth-key = t.path;

  inherit (vpn.vars) interface secret;
in

{
  # The address ranges every tailnet is numbered from. They are the
  # protocol's own and the same for everyone.
  vars.networks = [
    "100.64.0.0/10"
    "fd7a:115c:a1e0::/48"
  ];

  # The name the auth key is decrypted under.
  vars.secret = "vpn-key";

  # The interface the tailnet arrives on.
  vars.interface = "tailscale0";

  # A role this machine holds, written by whatever gives it the role.
  # Grants are made to roles, and the tailnet never hears of them.
  tag = define.collection {
    scope = host.scope;
    type = t.str;
  };

  # A machine or device on the tailnet, with every role it holds.
  node = define.collection {
    scope = datacenter.scope;

    type = {
      name = host.name.type;

      kind = t.default policy.vars.kind "host";

      tags = t.list vpn.tag.type;
    };
  };

  # Joins the machine to the tailnet, holding whatever roles the units on
  # it ask for.
  client = define.component (input: {
    # Offer this machine as a way out to the internet.
    type.exit-node = t.default t.bool false;

    uses = {
      inherit (host) name;
      inherit (server) url;
      tags = vpn.tag;
    };

    provides =
      {
        name,
        url,
        tags,
      }:
      [
        (vpn.node {
          inherit name;
          tags = lib.optional input.exit-node policy.vars.exit-node ++ tags;
        })

        (nixos.module (
          { config, ... }:
          {
            services.tailscale = {
              enable = true;
              authKeyFile = config.age.secrets.${secret}.path;

              # Who it is comes with the key. Offering the way out is
              # approved by the policy, for whoever holds the role.
              extraUpFlags = [
                "--login-server=${url}"
              ]
              ++ lib.optionals input.exit-node [ "--advertise-exit-node" ];
            };

            # The tailnet's ACL decides who reaches what, so nothing from it
            # is filtered here. The iptables firewall did this by accident:
            # tailscaled's accept came first. With nftables each table gets
            # its own verdict, and ours would drop.
            networking.firewall.trustedInterfaces = [ interface ];

            # tailscaled keeps its rules in tables of its own. Reloading the
            # firewall must leave them be, and a machine with an old
            # `stateVersion` defaults to flushing everything.
            networking.nftables.flushRuleset = false;

            # tailscaled reads the host's base resolver once at startup and never
            # re-reads it. It also registers itself with resolvconf exclusively, so
            # the merged `/etc/resolv.conf` lists only tailscaled, which it discards
            # as a loop. Starting before the DHCP client therefore leaves it with no
            # upstreams permanently: every name outside the tailnet SERVFAILs until
            # something re-triggers the config, and a host that builds on itself
            # can't resolve the binary cache.
            #
            # dhcpcd is `Type=forking`, so `network-online.target` is only reached
            # once the lease is in and the resolvconf record is written.
            #
            # Hosts that set `networking.nameservers` get a static resolvconf record
            # from early boot and never race. Ordering them here would stall
            # tailscaled behind a WAN lease, and on a router it would drag CoreDNS
            # (which starts after tailscaled) along with it — leaving the LAN
            # without DNS during an ISP outage, exactly when it's least welcome.
            systemd.services.tailscaled = lib.mkMerge [
              (lib.mkIf (config.networking.nameservers == [ ]) {
                wants = [ "network-online.target" ];
                after = [ "network-online.target" ];
              })

              # Left to guess, tailscaled counts the rules each backend holds
              # and can pick the one the machine no longer uses.
              (lib.mkIf config.networking.nftables.enable {
                environment.TS_DEBUG_FIREWALL_MODE = "nftables";
              })
            ];

            # Exit nodes require IP forwarding
            boot.kernel.sysctl = lib.mkIf input.exit-node {
              "net.ipv4.ip_forward" = 1;
              "net.ipv6.conf.all.forwarding" = 1;
            };
          }
        ))
      ];
  });

  unit = define.group (input: {
    type = {
      # Offer this machine as a way out to the internet.
      exit-node = t.default t.bool false;

      inherit auth-key;
    };

    includes = [
      (vpn.client { inherit (input) exit-node; })

      (secrets.use {
        name = secret;
        file = input.auth-key;
      })
    ];
  });
}
