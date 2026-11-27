# Every VM test. Each becomes a flake check: `just test dhcp`.
{ units, module, ... }:

let
  inherit (units) services;
in

{
  unit = module.group "unit" {
    config = [
      services.dhcp.vm-test.unit
      services.dns.vm-test.unit
      services.gateway.vm-test.unit
    ];
  };
}
