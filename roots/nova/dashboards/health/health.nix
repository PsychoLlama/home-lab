# Health: what the Withings scale, cuff and sleep mat report, by way of
# Home Assistant. Only queries live here. The numbers stay in the lab.
{ platform, define, ... }:

let
  inherit (platform) dashboards;
  inherit (dashboards.lib) stat timeseries;

  # What Home Assistant exports for one Withings sensor.
  withings = metric: name: ''homeassistant_sensor_${metric}{entity="sensor.withings_${name}"}'';

  weight = withings "weight_lb" "weight";
  goal = withings "weight_lb" "weight_goal";
  pulse = withings "unit_bpm" "heart_pulse";
  deep-sleep = withings "duration_h" "deep_sleep";

  pressure = [
    {
      expr = withings "pressure_mmhg" "systolic_blood_pressure";
      legend = "Systolic";
      color = "red";
    }
    {
      expr = withings "pressure_mmhg" "diastolic_blood_pressure";
      legend = "Diastolic";
      color = "blue";
    }
  ];
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "health";
        title = "Health";
        folder = "Health";

        # Measured a few times a day at most.
        period = "30d";
        refresh = "5m";

        rows = [
          {
            title = "Weight";

            panels = [
              (stat {
                title = "Weight";
                expr = weight;
                unit = "masslb";
                decimals = 1;
              })

              (stat {
                title = "Goal";
                expr = goal;
                unit = "masslb";
                decimals = 1;
              })

              (stat {
                title = "To Go";
                expr = "${weight} - on () ${goal}";
                unit = "masslb";
                decimals = 1;
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Weight";
                unit = "masslb";
                decimals = 1;

                series = [
                  {
                    expr = weight;
                    legend = "Weight";
                    color = "green";
                  }
                  {
                    expr = goal;
                    legend = "Goal";
                    color = "blue";
                  }
                ];
              })
            ];
          }

          {
            title = "Heart";

            panels = [
              (stat {
                title = "Blood Pressure";
                series = pressure;
                unit = "mmHg";
                decimals = 0;

                thresholds = [
                  {
                    above = 120;
                    color = "yellow";
                  }
                  {
                    above = 140;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "Pulse";
                expr = pulse;
                unit = "bpm";
                decimals = 0;
                color = "blue";

                thresholds = [
                  {
                    above = 50;
                    color = "green";
                  }
                  {
                    above = 100;
                    color = "yellow";
                  }
                  {
                    above = 120;
                    color = "red";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Blood Pressure";
                series = pressure;
                unit = "mmHg";
              })

              (timeseries {
                title = "Pulse";
                unit = "bpm";

                series = [
                  {
                    expr = pulse;
                    legend = "Pulse";
                    color = "red";
                  }
                ];
              })
            ];
          }

          {
            title = "Sleep";

            panels = [
              (stat {
                title = "Deep Sleep";
                expr = deep-sleep;
                unit = "h";
                decimals = 1;
                color = "red";
                thresholds = [
                  {
                    above = 1;
                    color = "green";
                  }
                ];
              })

              (stat {
                title = "In Bed";
                expr = ''homeassistant_binary_sensor_state{entity="binary_sensor.withings_in_bed"}'';

                values = {
                  "0" = {
                    text = "No";
                    color = "text";
                  };
                  "1" = {
                    text = "Yes";
                    color = "blue";
                  };
                };
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Deep Sleep";
                unit = "h";
                decimals = 1;

                series = [
                  {
                    expr = deep-sleep;
                    legend = "Deep Sleep";
                    color = "purple";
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
