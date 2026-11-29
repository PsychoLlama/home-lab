# Monitoring, home automation, and notifications.
{ platform, units, ... }:

let
  inherit (platform) hardware nixos services;
  inherit (units) hosts stacks;
in

{
  unit =
    hosts.instance
      {
        name = "rpi4-002";
        system = "aarch64-linux";
        address = "10.0.0.208";
        keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJLMZ6+HaPahE4gGIAWW/uGIl/y40p/rSfIhb5t4G+g9" ];
        exit-node = true;
      }
      [
        hardware.raspberry-pi-4.unit

        (services.ntfy.unit {
          subdomain = "ntfy";
          metrics = true;
        })

        stacks.observability.unit
        stacks.home-automation.unit

        (nixos.module {
          system.stateVersion = "21.11";
        })
      ];
}
