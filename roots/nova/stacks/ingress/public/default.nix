# The way in from the internet: a port of the house's address, forwarded
# to the proxy's public listener. Belongs on the machine `ingress.private`
# is on, with something there to keep its names in DNS.
{
  lib,
  platform,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  ingress.public = self;
  inherit (platform) network;
  inherit (platform.services)
    dynamic-dns
    gateway
    proxy
    vpn
    ;
in

{
  # The gateway sends the port to an address, so the machine must keep
  # one, and be known by its MAC address.
  forward = define.component {
    uses = { inherit (network) address mac; };

    provides =
      { address, mac }:
      [
        (gateway.port-forward {
          inherit address mac;
          tcp = [ proxy.vars.port ];
        })
      ];
  };

  # Every public route is served here, so its name leads here, and the
  # proxy is let through to its backend.
  names = define.component {
    uses.routes = platform.ingress.public;

    provides =
      { routes }:
      [
        (dynamic-dns.name.each (lib.unique (map (route: route.name) routes)))
        (vpn.server.grant.each (map root.stacks.ingress.private.lib.reach routes))
      ];
  };

  unit = define.group (input: {
    # The interface the internet arrives on.
    type.interface = t.str;

    includes = [
      (proxy.public { interfaces = [ input.interface ]; })
      ingress.public.forward
      ingress.public.names
    ];
  });
}
