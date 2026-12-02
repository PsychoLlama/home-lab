# ESPHome BME280 sensors: temperature, humidity, pressure. Each is a file
# here, saying what it is called and where it is. A sensor's name is its
# DHCP hostname, which service discovery records.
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
  inherit (platform) datacenter metrics;
in

{
  # Where each sensor is, for whoever shows what it reads. Dashboards
  # do, from outside the datacenter.
  location = define.collection {

    type = {
      name = host.name.type;

      # The room it is in: `Bedroom`.
      room = t.str;
    };
  };

  # One sensor.
  main = define.component (input: {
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
}
