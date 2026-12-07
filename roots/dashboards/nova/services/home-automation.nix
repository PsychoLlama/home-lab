# Home Assistant: whether it is up, what it costs to run, and which of the
# things it knows have gone quiet.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib)
    bars
    logs
    stat
    table
    timeseries
    ;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "home-automation";
        title = "Home Automation";
        folder = "Nova/Services";

        tags = [
          "nova"
          "service"
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Status";
                expr = ''up{job="home-assistant"}'';

                values = {
                  "0" = {
                    text = "Down";
                    color = "red";
                  };
                  "1" = {
                    text = "Up";
                    color = "green";
                  };
                };
              })

              (stat {
                title = "Uptime";
                expr = ''time() - process_start_time_seconds{job="home-assistant"}'';
                unit = "s";
              })

              (stat {
                title = "Memory";
                expr = ''process_resident_memory_bytes{job="home-assistant"}'';
                unit = "bytes";

                # 512 MiB, then 1 GiB.
                thresholds = [
                  {
                    above = 536870912;
                    color = "yellow";
                  }
                  {
                    above = 1073741824;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "CPU";
                expr = ''rate(process_cpu_seconds_total{job="home-assistant"}[5m]) * 100'';
                unit = "percent";
                decimals = 1;
              })

              (stat {
                title = "Open Files";
                expr = ''process_open_fds{job="home-assistant"}'';
                decimals = 0;
              })
            ];
          }

          {
            panels = [
              (stat {
                title = "Entities";
                expr = "count(homeassistant_entity_available)";
                decimals = 0;
              })

              (stat {
                title = "Unavailable";
                expr = ''count(homeassistant_entity_available{domain!="scene"} == 0) or vector(0)'';
                decimals = 0;

                thresholds = [
                  {
                    above = 1;
                    color = "yellow";
                  }
                  {
                    above = 5;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "Automations Triggered (24h)";
                expr = "sum(increase(homeassistant_automation_triggered_count_total[24h]))";
                decimals = 0;
              })

              (stat {
                title = "Lights";
                expr = ''count(homeassistant_entity_available{domain="light"})'';
                decimals = 0;
              })
            ];
          }

          {
            panels = [
              (bars {
                title = "Entities by Domain";
                decimals = 0;

                series = [
                  {
                    expr = "sort_desc(count by (domain) (homeassistant_entity_available))";
                    legend = "{{domain}}";
                  }
                ];
              })

              (table {
                title = "Unavailable Entities";

                labels = [
                  {
                    name = "domain";
                    title = "Domain";
                  }
                  {
                    name = "friendly_name";
                    title = "Entity";
                  }
                ];

                # When each was last heard from, for those that aren't
                # there now.
                values = [
                  {
                    expr = ''homeassistant_last_updated_time_seconds * 1000 and on (entity) (homeassistant_entity_available{domain!="scene"} == 0)'';
                    title = "Last Seen";
                    unit = "dateTimeFromNow";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Automation Triggers (1h)";
                decimals = 0;
                stacked = true;

                series = [
                  {
                    expr = "increase(homeassistant_automation_triggered_count_total[1h])";
                    legend = "{{friendly_name}}";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT="home-assistant.service"}'';
              })
            ];
          }
        ];
      })
    ];
  };
}
