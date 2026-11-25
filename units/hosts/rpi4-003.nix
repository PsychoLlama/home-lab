# Ingress, private and public.
{ units, ... }:

let
  inherit (units.platform) nixos;
  inherit (units) hardware services stacks;
in

nixos.scope
  {
    name = "rpi4-003";
    system = "aarch64-linux";
    address = "10.0.0.204";
    keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFsNbo3bbm0G11GAbRwnr944AitRyqoQMN4LG7rMsvpK" ];
  }
  [
    hardware.raspberry-pi-4
    (services.vpn { })
    stacks.ingress.public
    stacks.ingress.private

    (nixos.module {
      home-manager.users.root.home.stateVersion = "23.11";
      system.stateVersion = "21.05";
    })
  ]
