# Monitoring, home automation, and notifications.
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
          system.stateVersion = "21.11";
        })
      ];
}
