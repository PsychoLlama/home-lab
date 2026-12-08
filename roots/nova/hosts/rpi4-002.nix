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
        exit-node = true;
      }
      [
        hardware.raspberry-pi-4.unit
        (network.static-ip 2)

        stacks.home-automation.unit
        stacks.notifications.unit
        stacks.speaker.unit

        (nixos.module {
          system.stateVersion = "21.11";
        })
      ];
}
