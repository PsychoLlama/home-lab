{ lib, units, ... }:

let
  inherit (units.services.dns.lib) authoritative;
in

{
  # Wildcards and "@" collapse to the bare zone; everything else is a
  # fully-qualified name. Discovery zones pass through whole.
  testAuthoritativeNames = {
    expr = lib.sort lib.lessThan (authoritative {
      discovery = [ "dyn.example.com" ];

      zones = {
        "services.test" = [
          { name = "@"; }
          { name = "*"; }
          { name = "ingress"; }
        ];

        "host.services.test" = [ { name = "custom-record"; } ];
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
