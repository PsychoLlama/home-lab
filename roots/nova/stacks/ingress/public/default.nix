# The way in from the internet: a port of the house's address, forwarded
# to the proxy's public listener, and DNS that follows the address around.
# Belongs on the machine `ingress.private` is on.
{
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
    cloudflare-ddns
    dhcp
    gateway
    proxy
    ;
in

{
  # The gateway sends the port to an address, so the machine keeps one.
  forward = define.unit (input: {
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

  unit = define.group (input: {
    type = {
      # The interface the internet arrives on, and its MAC address.
      interface = t.str;
      mac = t.str;
    };

    includes = [
      (proxy.public { interfaces = [ input.interface ]; })
      (ingress.public.forward { inherit (input) mac; })
      (cloudflare-ddns.unit { credentials = ingress.private.vars.cloudflare-token; })
    ];
  });
}
