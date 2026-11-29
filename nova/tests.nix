# Every VM test. Each becomes a flake check: `just test dhcp`.
{ platform, define, ... }:

let
  inherit (platform) services;
in

{
  unit = define.group {
    includes = [
      services.dhcp.vm-test.unit
      services.dns.vm-test.unit
      services.gateway.vm-test.unit
      platform.home.vm-test.unit
      platform.programs.nushell.vm-test.unit
    ];
  };
}
