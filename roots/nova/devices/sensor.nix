# An ESPHome BME280 sensor: temperature, humidity, pressure. Its name is
# its DHCP hostname, which service discovery records.
{
  platform,
  types,
  self,
  define,
  ...
}:

let
  t = types;
  sensor = self;
  inherit (platform) datacenter host metrics;
in

{
  # Where each sensor is, for whoever shows what it reads.
  location = define.collection {
    scope = datacenter.scope;

    type = {
      name = host.name.type;

      # The room it is in: `Bedroom`.
      room = t.str;
    };
  };

  unit = define.component (input: {
    inherit (sensor.location) type;

    uses = { inherit (datacenter) host-domain; };

    provides =
      { host-domain }:
      [
        (sensor.location input)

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
