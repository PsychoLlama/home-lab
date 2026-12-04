# Storage, monitoring, logs and traces: all of it is kept on the pool.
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
  inherit (stacks.storage.pool.vars) datasets;
in

{
  unit =
    hosts.instance
      {
        name = "nas-001";
        interface = "enP4p65s0";
        keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOx6MIH8pVfBi0dckuIgssJO5JzlnEKrJrhNSPs7giTR" ];
      }
      [
        hardware.cm3588.unit
        (network.static-ip 4)

        stacks.storage.unit
        (stacks.observability.unit {
          data-dir = datasets.metrics;
          logs-dir = datasets.logs;
          traces-dir = datasets.traces;
          archive-dir = datasets.archive;
        })

        (nixos.module {
          system.stateVersion = "25.05";
        })
      ];
}
