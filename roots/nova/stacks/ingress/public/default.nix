# The way in from the internet: a port of the house's address, forwarded
# to the proxy's public listener, and DNS that follows the address around.
# Belongs on the machine `ingress.private` is on.
{
  lib,
  platform,
  root,
  types,
  self,
  define,
  ...
}:

let
  t = types;
  ingress.public = self;
  ingress.private = root.stacks.ingress.private;
  inherit (platform) host;
  inherit (platform.services)
    dynamic-dns
    gateway
    proxy
    ;
in

{
  # The gateway sends the port to an address, so the machine must keep
  # one, and be known by its MAC address.
  forward = define.component {
    uses = { inherit (host) address mac; };

    provides =
      { address, mac }:
      [
        (gateway.port-forward {
          inherit address mac;
          tcp = [ proxy.vars.port ];
        })
      ];
  };

  # Every public route is served here, so its name leads here.
  names = define.component {
    uses.routes = platform.ingress.public;

    provides = { routes }: [ (dynamic-dns.name.each (lib.unique (map (route: route.name) routes))) ];
  };

  unit = define.group (input: {
    # The interface the internet arrives on.
    type.interface = t.str;

    includes = [
      (proxy.public { interfaces = [ input.interface ]; })
      ingress.public.forward
      ingress.public.names
      (dynamic-dns.unit { credentials = ingress.private.vars.cloudflare-token; })
    ];
  });
}
