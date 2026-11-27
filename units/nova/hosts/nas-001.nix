# Storage.
{ units, module, ... }:

let
  inherit (units.platform) host nixos;
  inherit (units) hardware services stacks;
in

{
  unit = module.group "unit" {
    config = [
      (host.scope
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
            home-manager.users.root.home.stateVersion = "25.05";
            system.stateVersion = "25.05";
          })
        ]
      )
    ];
  };
}
