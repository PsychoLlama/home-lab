# Home automation and notifications.
{
  host,
  platform,
  root,
  ...
}:

let
  inherit (platform) hardware network;
  inherit (host) nixos;
  inherit (root) hosts stacks;
in

{
  unit =
    hosts.instance
      {
        name = "rpi4-002";
        interface = "end0";
        keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJLMZ6+HaPahE4gGIAWW/uGIl/y40p/rSfIhb5t4G+g9" ];
        exit-node = true;
      }
      [
        hardware.raspberry-pi-4.unit
        (network.static-ip 2)

        stacks.home-automation.unit
        stacks.notifications.unit

        (nixos.module {
          system.stateVersion = "21.11";
        })
      ];
}
