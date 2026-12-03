# ESPHome BME280 sensors: temperature, humidity, pressure. Each is a file
# here, saying what it is called, where it is, and the address it keeps on
# the IoT network.
{
  host,
  platform,
  types,
  self,
  define,
  ...
}:

let
  t = types;
  sensors = self;
  inherit (platform) datacenter metrics network;
in

{
  # Where each sensor is, for whoever shows what it reads. Dashboards
  # do, from outside the datacenter.
  location = define.collection {
    type = sensors.vars.location-type;
  };

  vars.location-type = {
    name = host.name.type;

    # The room it is in: `Bedroom`.
    room = t.str;
  };

  # What is read from a sensor, and where it is said to be.
  readings = define.component (input: {
    inherit (sensors.location) type;

    uses = { inherit (datacenter) host-domain; };

    provides =
      { host-domain }:
      [
        (sensors.location input)

        (metrics.scrape {
          job = "bme280";
          host = input.name;
          address = "${input.name}.${host-domain}";
          port = 80;
          interval = "30s";

          # A year or two back is when these are worth the most: what the
          # apartment was like last summer.
          archive = true;
        })
      ];
  });

  # One sensor.
  main = define.group (input: {
    type = sensors.vars.location-type // {
      inherit (network.vars.claim-type) host;
      mac = network.mac.type;
    };

    includes = [
      (sensors.readings { inherit (input) name room; })

      (network.device {
        network = "iot";
        inherit (input) name host mac;
      })
    ];
  });
}
