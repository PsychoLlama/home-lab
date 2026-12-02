# ESPHome BME280 sensors: temperature, humidity, pressure. Their names
# are their DHCP hostnames, which service discovery records.
{
  platform,
  self,
  define,
  ...
}:

let
  sensors = self;
  inherit (platform) datacenter metrics;
in

{
  vars.names = [
    "esp-001" # Bedroom
    "esp-002" # Living room
  ];

  unit = define.component {
    uses = { inherit (datacenter) host-domain; };

    provides =
      { host-domain }:
      map (
        name:
        metrics.scrape {
          job = "bme280";
          host = name;
          address = "${name}.${host-domain}";
          port = 80;
          interval = "30s";

          # A year or two back is when these are worth the most: what the
          # apartment was like last summer.
          archive = true;
        }
      ) sensors.vars.names;
  };
}
