# ESPHome BME280 sensors: temperature, humidity, pressure. Their names
# are their DHCP hostnames, which service discovery records.
{ rhizome, units, ... }:

let
  inherit (units.platform) datacenter prometheus;

  sensors = [
    "esp-001" # Bedroom
    "esp-002" # Living room
  ];
in

rhizome.unit "sensors" {
  unit = rhizome.component {
    uses = { inherit (datacenter) zone; };

    config =
      { zone }:
      map (
        name:
        prometheus.target {
          job = "bme280";
          host = name;
          address = "${name}.host.${zone.datacenter}.${zone.domain}";
          port = 80;
        }
      ) sensors;
  };
}
