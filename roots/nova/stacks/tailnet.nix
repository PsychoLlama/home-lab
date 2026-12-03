# The tailnet's coordination server, reachable from the internet: a phone
# away from the house has to find it.
#
# The machine it is on needs an address and a MAC address to its name, so
# the gateway can send the relay's port to it, the public proxy to be
# served from behind, and something to keep its name in DNS.
{
  platform,
  self,
  define,
  ...
}:

let
  tailnet = self;
  inherit (platform) network;
  inherit (platform.services) gateway vpn;
in

{
  # The router's address on the tailnet. Headscale hands addresses out in
  # the order machines join and keeps them, so the router joined first.
  vars.router = "100.64.0.1";

  forward = define.component {
    uses = { inherit (network) address mac; };

    provides =
      { address, mac }:
      [
        (gateway.port-forward {
          inherit address mac;
          udp = [ vpn.server.vars.relay-port ];
        })
      ];
  };

  unit = define.group {
    includes = [
      (vpn.server.unit {
        subdomain = "vpn";
        resolver = tailnet.vars.router;
      })

      tailnet.forward
    ];
  };
}
