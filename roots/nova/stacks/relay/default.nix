# The lab's iroh relay, reachable from the internet. For my own apps and
# experiments: the public relays limit how much passes through them.
#
# The machine it is on needs an address and a MAC address to its name, so
# the gateway can send the relay's ports to it.
{
  platform,
  root,
  self,
  define,
  ...
}:

let
  relay = self;
  ingress.private = root.stacks.ingress.private;
  inherit (platform) host services;
  inherit (platform.services) dynamic-dns gateway;
  inherit (ingress.private.vars) cloudflare-token;
in

{
  forward = define.component {
    uses = { inherit (host) address mac; };

    provides =
      { address, mac }:
      [
        (gateway.port-forward {
          inherit address mac;
          tcp = [ services.relay.vars.port ];
          udp = [ services.relay.vars.discovery-port ];
        })
      ];
  };

  unit = define.group {
    includes = [
      (services.relay.unit {
        subdomain = "relay";
        token = ./token.age;
        credentials = cloudflare-token;
      })

      relay.forward
      (dynamic-dns.unit { credentials = cloudflare-token; })
    ];
  };
}
