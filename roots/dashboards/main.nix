# Main: what Grafana opens to. The ways into Explore, what is firing, and
# every board by what it is. Grafana's own menu lists a good deal more
# than the lab uses, and its folders open closed.
{
  lib,
  nova,
  root,
  self,
  define,
  ...
}:

let
  main = self;
  dashboards = root;

  inherit (dashboards.lib) alerts boards links;
  inherit (nova.stacks.observability) grafana;
in

{
  lib = {
    /**
      The address of Explore, asking the datasource with this `uid`
      about the last hour.

      # Type

      ```
      explore :: String -> String
      ```
    */
    explore =
      uid:
      "/explore?schemaVersion=1&panes="
      + lib.escapeURL (
        lib.strings.toJSON {
          explore = {
            datasource = uid;

            queries = [
              {
                refId = "A";
                datasource = { inherit uid; };
              }
            ];

            range = {
              from = "now-1h";
              to = "now";
            };
          };
        }
      );
  };

  unit = define.component {
    uses = { inherit grafana; };

    provides =
      { grafana }:
      [
        # It has no tags of its own, so it never lists itself.
        (dashboards.board {
          name = "main";
          title = "Main";

          rows = [
            {
              panels = [
                (links {
                  title = "";
                  width = 6;

                  links = [
                    {
                      title = "Logs";
                      url = main.lib.explore grafana.datasources.logs;
                    }
                    {
                      title = "Metrics";
                      url = main.lib.explore grafana.datasources.metrics;
                    }
                    {
                      title = "Traces";
                      url = main.lib.explore grafana.datasources.traces;
                    }
                  ];
                })

                (alerts { title = "Alerts"; })
              ];
            }

            {
              title = "Dashboards";

              panels = [
                (boards {
                  title = "Services";

                  tags = [
                    "nova"
                    "service"
                  ];
                })

                (boards {
                  title = "Hosts";

                  tags = [
                    "nova"
                    "host"
                  ];
                })

                (boards {
                  title = "Claude";
                  tags = [ "claude" ];
                })

                (boards {
                  title = "Personal";
                  tags = [ "personal" ];
                })
              ];
            }
          ];
        })
      ];
  };
}
