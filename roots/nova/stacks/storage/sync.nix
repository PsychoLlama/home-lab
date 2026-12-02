# Syncthing: folders kept in step with my other devices.
{
  platform,
  root,
  self,
  define,
  ...
}:

let
  sync = self;
  inherit (platform)
    dashboards
    datacenter
    firewall
    host
    ingress
    metrics
    nixos
    ;
  inherit (platform.dashboards.lib) stat table timeseries;
  inherit (platform.services) volumes;
  inherit (root.stacks.storage) pool;
  inherit (sync.vars) port;
  inherit (pool.vars) datasets;

  # A PromQL expression for each folder, named as its settings name it.
  folder =
    expr:
    "sum by (label, type, paused) (${expr} * on (folder) group_left (label, type, paused) syncthing_config_folder_info)";
in

{
  # Where the web UI listens. It serves its metrics there too.
  vars.port = 8384;

  unit = define.component {
    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (ingress.private {
          name = "syncthing.${zone.domain}";
          backend = {
            host = name;
            inherit port;
          };
        })

        (metrics.scrape {
          job = "syncthing";
          host = name;
          inherit port;
        })

        (dashboards.board {
          name = "syncthing";
          title = "Syncthing";

          rows = [
            {
              panels = [
                (stat {
                  title = "Active Connections";
                  expr = "sum(syncthing_connections_active)";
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
                  expr = "count(syncthing_config_device_info)";
                  color = "blue";
                })
                (stat {
                  title = "Configured Folders";
                  expr = "count(syncthing_config_folder_info)";
                  color = "purple";
                })

                (stat {
                  title = "Files Updated (24h)";
                  expr = "sum(increase(syncthing_db_files_updated_total[24h]))";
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
                      expr = "sum by (name, paused) (syncthing_connections_active * on (device) group_left (name, paused) syncthing_config_device_info)";
                      title = "Active Connections";
                    }
                  ];
                })

                (table {
                  title = "Folder Status";

                  labels = [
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
                      legend = "{{operation}}";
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
                      legend = "{{event}} {{state}}";
                    }
                  ];
                })
              ];
            }
          ];
        })

        (firewall.tcp { port = 22000; }) # Sync

        (firewall.udp.each [
          { port = 22000; } # QUIC
          { port = 21027; } # LAN discovery
        ])

        # `syncthing-init` applies the settings and requires Syncthing.
        (nixos.module (
          volumes.lib.bind datasets.syncthing {
            services = [
              "syncthing"
              "syncthing-init"
            ];
          }
        ))

        (nixos.module {
          services.syncthing = {
            enable = true;
            dataDir = datasets.syncthing;
            configDir = "${datasets.syncthing}/.config";
            guiAddress = "0.0.0.0:${toString port}";

            settings = {
              options.urAccepted = 3;
              gui.theme = "dark";

              folders."${datasets.syncthing}/attic" = {
                id = "attic";
                label = "Attic";
                devices = [
                  "laptop"
                  "phone"
                ];
              };

              devices = {
                laptop = {
                  addresses = [ "tcp://ava" ];
                  id = "JPX6IWF-HZIA465-YNSYU4H-YTHKJL6-CO3KN66-EKMNT7O-7DBTGWI-V6ICAQN";
                };

                phone = {
                  addresses = [ "tcp://pixel-7" ];
                  id = "7B5KM6T-7NXKMY5-KM7TIQJ-WFX2OBO-OHMZOPA-HAXTV5B-5RNKXFM-OEF5AAL";
                };
              };
            };
          };
        })
      ];
  };
}
