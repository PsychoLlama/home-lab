# Every VM test. Each becomes a flake check: `just test dhcp`.
{ units, ... }:

let
  inherit (units) services;
in

{
  unit = [
    services.dhcp.vm-test
    services.dns.vm-test
    services.gateway.vm-test
  ];
}
