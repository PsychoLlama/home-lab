# Monitoring, home automation, and notifications.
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
          name = "rpi4-002";
          system = "aarch64-linux";
          address = "10.0.0.208";
          keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJLMZ6+HaPahE4gGIAWW/uGIl/y40p/rSfIhb5t4G+g9" ];
        }
        [
          hardware.raspberry-pi-4.unit
          (services.vpn.unit { exit-node = true; })
          services.ntfy.unit
          stacks.observability.unit
          stacks.home-automation.unit

          (nixos.module {
            home-manager.users.root.home.stateVersion = "23.11";
            system.stateVersion = "21.11";
          })
        ]
      )
    ];
  };
}
