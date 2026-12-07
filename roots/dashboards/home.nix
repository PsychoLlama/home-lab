# Home: what the apartment is like right now. Climate from the sensor in
# each room, and light and motion from the one in the hallway.
{
  lib,
  nova,
  root,
  define,
  ...
}:

let
  dashboards = root;
  inherit (dashboards.lib)
    bars
    stat
    table
    timeseries
    ;
  inherit (nova.devices) sensors;

  # A room keeps its colour on every panel, in the order rooms are given.
  palette = [
    "blue"
    "purple"
    "green"
    "yellow"
  ];

  # The motion sensor in the hallway, which Home Assistant reads.
  hallway = metric: name: ''homeassistant_${metric}{entity="${name}"}'';

  fahrenheit = expr: "${expr} * 9/5 + 32";
in

{
  unit = define.component {
    uses = {
      inherit (sensors) location;
    };

    provides =
      { location }:
      let
        # A series for each room's sensor, from a PromQL expression of
        # its name.
        rooms =
          expr:
          lib.zipListsWith (location: color: {
            expr = expr ''{instance="${location.name}"}'';
            legend = location.room;
            inherit color;
          }) location palette;

        temperature = [
          {
            expr = fahrenheit (hallway "sensor_temperature_celsius" "sensor.motion_sensor_temperature");
            legend = "Hallway";
            color = "orange";
          }
        ]
        ++ rooms (sensor: fahrenheit "bme280_temperature_celsius${sensor}");

        humidity = rooms (sensor: "bme280_humidity_percent${sensor}");
        pressure = rooms (sensor: "bme280_pressure_pascals${sensor} / 100");
        illuminance = hallway "sensor_illuminance_lx" "sensor.motion_sensor_illuminance";
      in
      [
        (dashboards.board {
          name = "home";
          title = "Home";
          tags = [ "personal" ];
          period = "24h";
          refresh = "1m";

          rows = [
            {
              title = "Climate";

              panels = [
                (stat {
                  title = "Temperature";
                  series = temperature;
                  unit = "fahrenheit";
                  trend = true;
                  color = "blue";

                  thresholds = [
                    {
                      above = 64;
                      color = "green";
                    }
                    {
                      above = 75;
                      color = "yellow";
                    }
                    {
                      above = 82;
                      color = "red";
                    }
                  ];
                })

                (stat {
                  title = "Humidity";
                  series = humidity;
                  unit = "percent";
                  trend = true;
                  color = "red";

                  # Comfortable between 40 and 60, and worse either way.
                  thresholds = [
                    {
                      above = 30;
                      color = "yellow";
                    }
                    {
                      above = 40;
                      color = "green";
                    }
                    {
                      above = 60;
                      color = "yellow";
                    }
                    {
                      above = 70;
                      color = "red";
                    }
                  ];
                })

                (stat {
                  title = "Atmospheric Pressure";
                  series = pressure;
                  unit = "pressurehpa";
                  decimals = 1;
                  trend = true;
                })
              ];
            }

            {
              panels = [
                (timeseries {
                  title = "Temperature";
                  series = temperature;
                  unit = "fahrenheit";
                })

                (timeseries {
                  title = "Humidity";
                  series = humidity;
                  unit = "percent";
                })

                (timeseries {
                  title = "Atmospheric Pressure";
                  series = pressure;
                  unit = "pressurehpa";
                  decimals = 1;
                })
              ];
            }

            {
              title = "Light";

              panels = [
                (stat {
                  title = "Illuminance";
                  expr = illuminance;
                  unit = "lux";
                  trend = true;
                  color = "dark-blue";

                  thresholds = [
                    {
                      above = 10;
                      color = "blue";
                    }
                    {
                      above = 100;
                      color = "yellow";
                    }
                    {
                      above = 500;
                      color = "orange";
                    }
                  ];
                })
              ];
            }

            {
              panels = [
                (timeseries {
                  title = "Illuminance";
                  unit = "lux";

                  series = [
                    {
                      expr = illuminance;
                      legend = "Hallway";
                      color = "orange";
                    }
                  ];
                })

                (table {
                  title = "Lights";

                  labels = [
                    {
                      name = "friendly_name";
                      title = "Light";
                    }
                  ];

                  values = [
                    {
                      expr = "homeassistant_light_brightness_percent";
                      title = "Brightness";
                      unit = "percent";
                    }
                  ];
                })
              ];
            }

            {
              title = "Activity";

              panels = [
                (timeseries {
                  title = "Motion";
                  stacked = true;

                  # Seen or not.
                  min = 0;
                  max = 1;

                  series = [
                    {
                      expr = "max_over_time(${hallway "binary_sensor_state" "binary_sensor.motion_sensor_motion"}[2m])";
                      legend = "Hallway";
                      color = "orange";
                    }
                  ];
                })

                (bars {
                  title = "Batteries";
                  unit = "percent";
                  min = 0;
                  max = 100;
                  color = "red";

                  thresholds = [
                    {
                      above = 20;
                      color = "yellow";
                    }
                    {
                      above = 50;
                      color = "green";
                    }
                  ];

                  series = [
                    {
                      expr = "sort(homeassistant_sensor_battery_percent)";
                      legend = "{{friendly_name}}";
                    }
                  ];
                })
              ];
            }
          ];
        })
      ];
  };
}
