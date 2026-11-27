# Ingress, private and public.
{ units, define, ... }:

let
  inherit (units.platform) host nixos;
  inherit (units) hardware services stacks;
in

{
  unit = define.group {
    includes = [
      (host.instance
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
            home-manager.users.root.home.stateVersion = "23.11";
            system.stateVersion = "21.05";
          })
        ]
      )
    ];
  };
}
