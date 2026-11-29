# Storage.
{ platform, units, ... }:

let
  inherit (platform) host nixos;
  inherit (platform) hardware services;
  inherit (units) stacks;
in

{
  unit =
    host.instance
      {
        name = "nas-001";
        system = "aarch64-linux";
        address = "10.0.0.15";
        keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOx6MIH8pVfBi0dckuIgssJO5JzlnEKrJrhNSPs7giTR" ];
      }
      [
        hardware.cm3588.unit
        (services.vpn.unit { })
        stacks.file-server.unit

        (nixos.module {
          system.stateVersion = "25.05";
        })
      ];
}
