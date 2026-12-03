{ lib, root, ... }:

let
  inherit (root.services.dns.lib) authoritative;
in

{
  # Wildcards and "@" collapse to the bare zone; everything else is a
  # fully-qualified name. A zone answered whole is itself, once.
  testAuthoritativeNames = {
    expr = lib.sort lib.lessThan (authoritative {
      whole = [ "dyn.example.com" ];

      zones = {
        "services.test" = [
          { name = "@"; }
          { name = "*"; }
          { name = "ingress"; }

          # Answered here, and delegated by nobody.
          {
            name = "inside";
            lan-only = true;
          }
        ];

        "host.services.test" = [ { name = "custom-record"; } ];

        "dyn.example.com" = [
          { name = "one"; }
          { name = "two"; }
        ];
      };
    });

    expected = [
      "custom-record.host.services.test"
      "dyn.example.com"
      "ingress.services.test"
      "services.test"
    ];
  };
}
