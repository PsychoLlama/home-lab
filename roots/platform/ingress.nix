# Ways in. A service says where it would like to be reached, and whichever
# machine terminates that kind of traffic picks it up.
{
  types,
  root,
  define,
  ...
}:

let
  t = types;
  inherit (root) datacenter host;
in

{
  # Reachable from the tailnet, behind the reverse proxy.
  private = define.collection {
    scope = datacenter.scope;

    type = {
      # The name it is served under.
      name = t.str;

      # Where it listens.
      backend = {
        host = host.name.type;
        port = t.int;
      };

      # Whether the backend speaks TLS: null for no, true to verify its
      # certificate, false to accept any.
      tls-verify = t.default (t.either t.bool t.null) null;

      # Strip Origin and Referer, for backends that reject proxied
      # requests as cross-origin.
      strip-origin = t.default t.bool false;

      # WebSocket and SSE backends. Disables timeouts.
      streaming = t.default t.bool false;
    };

  };

  # Reachable from the internet, at the proxy's public listener.
  public = define.collection {
    scope = datacenter.scope;

    type = {
      # The name it is served under.
      name = t.str;

      # Where it listens.
      backend = {
        host = host.name.type;
        port = t.int;
      };

      # Only paths this regex matches in full, when given. The rest of the
      # name is not served.
      path = t.default (t.either t.str t.null) null;
    };

  };
}
