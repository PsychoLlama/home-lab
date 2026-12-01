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
    dhcp
    dynamic-dns
    gateway
    proxy
    ;
in

{
  # The gateway sends the port to an address, so the machine keeps one.
  forward = define.component (input: {
    type.mac = t.str;
    uses = { inherit (host) address; };

    provides =
      { address }:
      [
        (dhcp.reservation {
          inherit address;
          inherit (input) mac;
        })

        (gateway.port-forward {
          inherit address;
          inherit (input) mac;
          tcp = [ proxy.vars.port ];
        })
      ];
  });

  # Every public route is served here, so its name leads here.
  names = define.component {
    uses.routes = platform.ingress.public;

    provides = { routes }: [ (dynamic-dns.name.each (lib.unique (map (route: route.name) routes))) ];
  };

  unit = define.group (input: {
    type = {
      # The interface the internet arrives on, and its MAC address.
      interface = t.str;
      mac = t.str;
    };

    includes = [
      (proxy.public { interfaces = [ input.interface ]; })
      (ingress.public.forward { inherit (input) mac; })
      ingress.public.names
      (dynamic-dns.unit { credentials = ingress.private.vars.cloudflare-token; })
    ];
  });
}
