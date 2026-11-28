# Every VM test. Each becomes a flake check: `just test dhcp`.
{ units, define, ... }:

let
  inherit (units) services;
in

{
  unit = define.group {
    includes = [
      services.dhcp.vm-test.unit
      services.dns.vm-test.unit
      services.gateway.vm-test.unit
      units.platform.home.vm-test.unit
      units.programs.nushell.vm-test.unit
    ];
  };
}
