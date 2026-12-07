# Syncthing: which devices are connected, and whether folders are in step.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib)
    logs
    stat
    table
    timeseries
    ;

  # A PromQL expression for each folder, named as its settings name it.
  # Every machine that syncs a folder has its own idea of it.
  folder =
    expr:
    "sum by (instance, label, type, paused) (${expr} * on (instance, folder) group_left (label, type, paused) syncthing_config_folder_info)";

  # A number for each machine running Syncthing, under its name.
  each = expr: [
    {
      expr = "${expr}";
      legend = "{{instance}}";
    }
  ];
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "sync";
        title = "File Sync";
        folder = "Nova/Services";

        tags = [
          "nova"
          "service"
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Active Connections";
                series = each "sum by (instance) (syncthing_connections_active)";
                color = "red";

                thresholds = [
                  {
                    above = 1;
                    color = "yellow";
                  }
                  {
                    above = 2;
                    color = "green";
                  }
                ];
              })

              (stat {
                title = "Configured Devices";
                series = each "count by (instance) (syncthing_config_device_info)";
                color = "blue";
              })
              (stat {
                title = "Configured Folders";
                series = each "count by (instance) (syncthing_config_folder_info)";
                color = "purple";
              })

              (stat {
                title = "Files Updated (24h)";
                series = each "sum by (instance) (increase(syncthing_db_files_updated_total[24h]))";
                decimals = 0;
                color = "orange";
              })
            ];
          }

          {
            panels = [
              (table {
                title = "Device Status";

                labels = [
                  {
                    name = "instance";
                    title = "On";
                  }
                  {
                    name = "name";
                    title = "Device";
                  }
                  {
                    name = "paused";
                    title = "Paused";
                  }
                ];

                values = [
                  {
                    expr = "sum by (instance, name, paused) (syncthing_connections_active * on (instance, device) group_left (name, paused) syncthing_config_device_info)";
                    title = "Active Connections";
                  }
                ];
              })

              (table {
                title = "Folder Status";

                labels = [
                  {
                    name = "instance";
                    title = "On";
                  }

                  {
                    name = "label";
                    title = "Folder";
                  }

                  {
                    name = "type";
                    title = "Type";
                  }

                  {
                    name = "paused";
                    title = "Paused";
                  }
                ];

                # A folder's settings are labels on one series, and what
                # it holds is on another. `group_left` brings them
                # together: its `type` is the folder's, not `bytes`.
                values = [
                  {
                    expr = folder ''syncthing_model_folder_summary{scope="local", type="bytes"}'';
                    title = "Size";
                    unit = "bytes";
                  }

                  {
                    expr = folder ''syncthing_model_folder_summary{scope="need", type="bytes"}'';
                    title = "Out of Sync";
                    unit = "bytes";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Files Updated";
                unit = "ops";
                series = [
                  {
                    expr = "rate(syncthing_db_files_updated_total[5m])";
                    legend = "{{instance}}";
                  }
                ];
              })

              (timeseries {
                title = "FS Operations";
                unit = "Bps";
                series = [
                  {
                    expr = "rate(syncthing_fs_operation_bytes_total[5m])";
                    legend = "{{instance}} {{operation}}";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Events";
                unit = "ops";
                series = [
                  {
                    expr = "rate(syncthing_events_total[5m])";
                    legend = "{{instance}} {{event}} {{state}}";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT="syncthing.service"}'';
              })
            ];
          }
        ];
      })
    ];
  };
}
