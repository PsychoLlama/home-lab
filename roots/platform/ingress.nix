# Ways in. A service says where it would like to be reached, and whichever
# machine terminates that kind of traffic picks it up.
{
  types,
  host,
  root,
  define,
  ...
}:

let
  t = types;
  inherit (root) datacenter;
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
      tls-verify = t.optional t.bool;

      # Strip Origin and Referer, for backends that reject proxied
      # requests as cross-origin.
      strip-origin = t.default t.bool false;

      # WebSocket and SSE backends. Disables timeouts.
      streaming = t.default t.bool false;

      # Whether keys may still be agreed with the name in a way a quantum
      # computer could undo, or over TLS before 1.3. For a client that
      # cannot be made to do better.
      classical-tls = t.default t.bool false;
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
      path = t.optional t.str;

      # Whether the internet may still agree keys with the name in a way
      # a quantum computer could undo, or over TLS before 1.3. For a
      # caller that cannot be made to do better.
      classical-tls = t.default t.bool false;
    };

  };
}
