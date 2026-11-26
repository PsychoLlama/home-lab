# Nova, the lab's only datacenter.
{ units, ... }:

let
  inherit (units.nova) devices hosts;

  # A /24 whose gateway is `.1`, handing out the given range.
  network = prefix: start: end: {
    ipv4 = {
      cidr = "${prefix}.1/24";
      dhcp.pools = [
        {
          start = "${prefix}.${toString start}";
          end = "${prefix}.${toString end}";
        }
      ];
    };
  };
in

{
  unit =
    units.platform.datacenter.scope
      {
        name = "nova";
        domain = "selfhosted.city";
        tailnet = "taila3423a.ts.net";

        networks = {
          datacenter = network "10.0.0" 10 200;
          home = network "10.0.1" 10 250;
          iot = network "10.0.2" 10 250;
          work = network "10.0.3" 10 250;
          guest = network "10.0.4" 10 250;
        };
      }
      [
        hosts.nas-001.unit
        hosts.rpi4-001.unit
        hosts.rpi4-002.unit
        hosts.rpi4-003.unit

        devices.access-point.unit
        devices.xbox.unit
        devices.withings.unit
        devices.sensors.unit
      ];
}
