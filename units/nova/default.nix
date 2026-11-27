# Nova, the lab's only datacenter.
{ units, module, ... }:

let
  inherit (units.nova) devices hosts;

  inherit (units.platform.network.lib) v4;

  # A network named by its gateway's address, handing out the hosts from
  # `start` to `end`.
  network = cidr: start: end: {
    inherit cidr;

    pools = [
      {
        start = v4.host cidr start;
        end = v4.host cidr end;
      }
    ];
  };
in

{
  unit = module.group "unit" {
    config = [
      (units.platform.datacenter.scope
        {
          name = "nova";
          domain = "selfhosted.city";
          tailnet = "taila3423a.ts.net";

          networks = {
            datacenter = network "10.0.0.1/24" 10 200;
            home = network "10.0.1.1/24" 10 250;
            iot = network "10.0.2.1/24" 10 250;
            work = network "10.0.3.1/24" 10 250;
            guest = network "10.0.4.1/24" 10 250;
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
        ]
      )
    ];
  };
}
