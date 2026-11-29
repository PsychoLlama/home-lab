# Ingress, private and public.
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
        name = "rpi4-003";
        system = "aarch64-linux";
        address = "10.0.0.204";
        keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFsNbo3bbm0G11GAbRwnr944AitRyqoQMN4LG7rMsvpK" ];
      }
      [
        hardware.raspberry-pi-4.unit
        (services.vpn.unit { })
        stacks.ingress.public.unit
        stacks.ingress.private.unit

        (nixos.module {
          system.stateVersion = "21.05";
        })
      ];
}
