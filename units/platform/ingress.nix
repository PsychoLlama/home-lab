# Ways in. A service says where it would like to be reached, and whichever
# machine terminates that kind of traffic picks it up.
{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) level;
in

{
  # Reachable from the tailnet, behind the reverse proxy.
  private = rhizome.channel "ingress.private" {
    level = level.fleet;

    type.input = {
      # The name it is served under.
      name = t.str;

      # Where it listens, as `host:port`.
      backend = t.str;

      # The tag carried by the machine it runs on.
      tag = t.str;

      # Whether the backend speaks TLS: null for no, true to verify its
      # certificate, false to accept any.
      tls-verify = t.default t.any null;

      # Strip Origin and Referer, for backends that reject proxied
      # requests as cross-origin.
      strip-origin = t.default t.bool false;

      # WebSocket and SSE backends. Disables timeouts.
      streaming = t.default t.bool false;
    };

    merge = rhizome.merge.list;
    optional = true;
  };

  # Reachable from the internet, through the tunnel.
  public = rhizome.channel "ingress.public" {
    level = level.fleet;

    type.input = {
      # Subdomain of the lab's domain.
      name = t.str;

      # Where the tunnel sends it.
      service = t.str;

      # Only paths matching this regex, when given.
      path = t.default t.any null;

      tls-verify = t.default t.bool true;
    };

    merge = rhizome.merge.list;
    optional = true;
  };
}
