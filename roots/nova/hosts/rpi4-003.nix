# Ingress, private and public, the iroh relay, and the tailnet's server.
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
        name = "rpi4-003";
        interface = "end0";
        mac = "dc:a6:32:77:bb:82";
        keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFsNbo3bbm0G11GAbRwnr944AitRyqoQMN4LG7rMsvpK" ];
      }
      [
        hardware.raspberry-pi-4.unit
        (network.static-ip 3)

        stacks.ingress.private.unit

        (stacks.ingress.public.unit { interface = "end0"; })
        stacks.relay.unit
        stacks.tailnet.unit
        stacks.dynamic-dns.unit

        (nixos.module {
          system.stateVersion = "21.05";
        })
      ];
}
