# Ways in. A service says where it would like to be reached, and whichever
# machine terminates that kind of traffic picks it up.
{
  rhizome,
  units,
  define,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) datacenter;
in

{
  # Reachable from the tailnet, behind the reverse proxy.
  private = define.fact (
    { many, as, ... }: {
      scope = datacenter.scope;

      type = {
        # The name it is served under.
        name = t.str;

        # Where it listens, as `host:port`.
        backend = t.str;

        # The tag carried by the machine it runs on.
        tag = units.services.vpn.tag.type;

        # Whether the backend speaks TLS: null for no, true to verify its
        # certificate, false to accept any.
        tls-verify = t.default (t.either t.bool t.null) null;

        # Strip Origin and Referer, for backends that reject proxied
        # requests as cross-origin.
        strip-origin = t.default t.bool false;

        # WebSocket and SSE backends. Disables timeouts.
        streaming = t.default t.bool false;
      };

      holds = many as.list;
      allow-unread = true;
    }
  );

  # Reachable from the internet, through the tunnel.
  public = define.fact (
    { many, as, ... }: {
      scope = datacenter.scope;

      type = {
        # Subdomain of the lab's domain.
        name = t.str;

        # Where the tunnel sends it.
        service = t.str;

        # Only paths matching this regex, when given.
        path = t.default (t.either t.str t.null) null;

        tls-verify = t.default t.bool true;
      };

      holds = many as.list;
      allow-unread = true;
    }
  );
}
