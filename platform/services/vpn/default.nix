# The tailnet. Access between machines is granted by tag, and Terraform
# applies the tags, so a machine only has to say which ones it carries.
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
  vpn = self;
  inherit (units)
    datacenter
    host
    nixos
    secrets
    ;

  # Tailscale OAuth client secret, for joining without anyone logging in.
  # Create at: https://login.tailscale.com/admin/settings/oauth
  # Scope: auth_keys (write), with tags containing every tag a node carries.
  auth-key = {
    # The encrypted file.
    source = t.path;

    # Its path from the repository root, as `secrets.nix` names it.
    file = t.str;
  };
in

{
  # The address ranges every tailnet is numbered from. They are Tailscale's
  # own and the same for everyone.
  values.networks = [
    "100.64.0.0/10"
    "fd7a:115c:a1e0::/48"
  ];

  # A tag this machine carries, written by whatever runs on it.
  tag = define.collection {
    scope = host.scope;
    type = t.str;
  };

  # A machine on the tailnet, with every tag it carries.
  node = define.collection {
    scope = datacenter.scope;
    allow-unread = true;

    type = {
      name = host.name.type;
      tags = t.list vpn.tag.type;
    };
  };

  # Joins the machine to the tailnet, carrying whatever tags the units on
  # it ask for.
  client = define.unit (input: {
    type = {
      # Offer this machine as a way out to the internet.
      exit-node = t.default t.bool false;

      inherit auth-key;
    };

    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      tags = vpn.tag;
    };

    provides =
      {
        zone,
        name,
        tags,
      }:
      [
        (vpn.node {
          inherit name;
          tags = lib.optional input.exit-node "exit-node" ++ tags;
        })

        (nixos.module (
          { config, ... }:
          {
            age.secrets.tailscale-oauth.file = input.auth-key.source;

            services.tailscale = {
              enable = true;
              authKeyFile = config.age.secrets.tailscale-oauth.path;

              # OAuth client secrets register ephemeral nodes by default, which the
              # control plane purges after a node is offline past a timeout. A single
              # extended outage (e.g. an ISP blip) then silently deletes every lab node
              # from the tailnet. Force non-ephemeral registration so nodes persist
              # across outages. preauthorized skips manual device approval.
              authKeyParameters = {
                ephemeral = false;
                preauthorized = true;
              };

              extraUpFlags =
                let
                  # Minimal tags for initial auth - Terraform manages the full set
                  initial = lib.concatMapStringsSep "," (tag: "tag:${tag}") [
                    "lab"
                    zone.datacenter
                  ];
                in
                [ "--advertise-tags=${initial}" ] ++ lib.optionals input.exit-node [ "--advertise-exit-node" ];
            };

            # The tailnet's ACL decides who reaches what, so nothing from it
            # is filtered here. The iptables firewall did this by accident:
            # tailscaled's accept came first. With nftables each table gets
            # its own verdict, and ours would drop.
            networking.firewall.trustedInterfaces = [ "tailscale0" ];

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
      (vpn.client input)
      (secrets.use { inherit (input.auth-key) file; })
    ];
  });
}
