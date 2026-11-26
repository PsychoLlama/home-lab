# The router.
{ units, ... }:

let
  inherit (units.platform) host nixos;
  inherit (units) hardware services stacks;
in

{
  unit =
    host.scope
      {
        name = "rpi4-001";
        system = "aarch64-linux";
        address = "10.0.0.1";
        keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAyb4vh9xDEEV+30G0UPMTSdtVq3Tyfgl9I9VRwf226v" ];
      }
      [
        hardware.raspberry-pi-4.unit
        (services.vpn.unit { })
        stacks.router.unit

        (nixos.module (
          { config, ... }:

          let
            inherit (config.lab.services.gateway.networks) datacenter home;
            inherit (config.lab.services.gateway) wan;
          in

          {
            # Assign sensible names to the network interfaces. Anything with vlans needs
            # a hardware-related filter to avoid conflicts with virtual devices.
            services.udev.extraRules = ''
              SUBSYSTEM=="net", ACTION=="add", ATTR{address}=="b0:a7:b9:2c:a9:b5", NAME="${home.interface}", ENV{ID_BUS}=="usb"
              SUBSYSTEM=="net", ACTION=="add", ATTR{address}=="dc:a6:32:e1:42:81", NAME="${datacenter.interface}"
              SUBSYSTEM=="net", ACTION=="add", ATTR{address}=="60:a4:b7:59:07:f2", NAME="${wan.interface}"
            '';

            home-manager.users.root.home.stateVersion = "23.11";
            system.stateVersion = "21.05";
          }
        ))
      ];
}
