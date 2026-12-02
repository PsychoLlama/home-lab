{ lib, root, ... }:

let
  inherit (root.lib) render stat table;

  board = panels: {
    name = "board";
    title = "Board";
    refresh = "30s";
    period = "6h";
    variables = [ ];

    rows = [
      {
        title = null;
        inherit panels;
      }
    ];
  };

  # What Grafana is told to do with a table of jobs showing `values`.
  transformations =
    values:
    (lib.head
      (render { metrics = "m"; } (board [
        (table {
          title = "t";

          labels = [
            {
              name = "job";
              title = "Job";
              opens = null;
            }
          ];

          inherit values;
        })
      ])).panels
    ).transformations;
in

{
  /**
    A table shows its labels and its numbers and nothing else, labels
    first. One number is `Value` to Grafana, and needs no merging.
  */
  testTableShowsLabelsThenValue = {
    expr = transformations [
      {
        expr = "up";
        title = "Up";
      }
    ];

    expected = [
      {
        id = "filterFieldsByName";

        options.include.names = [
          "job"
          "Value"
        ];
      }
      {
        id = "organize";

        options = {
          indexByName = {
            job = 0;
            Value = 1;
          };

          renameByName = {
            job = "Job";
            Value = "Up";
          };
        };
      }
      {
        id = "sortBy";
        options.sort = [ { field = "Job"; } ];
      }
    ];
  };

  /**
    Several numbers are a query each. Grafana names them by query, and
    only puts them on one row once they are merged.
  */
  testTableMergesSeveralValues = {
    expr = map (step: step.options.include.names or step.id) (
      lib.take 2 (transformations [
        {
          expr = "up";
          title = "Up";
        }
        {
          expr = "down";
          title = "Down";
        }
      ])
    );

    expected = [
      "merge"
      [
        "job"
        "Value #A"
        "Value #B"
      ]
    ];
  };

  /**
    A threshold recolours the number above it. Below the first, it is the
    panel's own colour.
  */
  testThresholdsStartFromPanelColor = {
    expr =
      (lib.head
        (render { metrics = "m"; } (board [
          (stat {
            title = "s";
            expr = "up";
            color = "blue";

            thresholds = [
              {
                above = 1;
                color = "red";
              }
            ];
          })
        ])).panels
      ).fieldConfig.defaults.thresholds.steps;

    expected = [
      {
        color = "blue";
        value = null;
      }
      {
        color = "red";
        value = 1;
      }
    ];
  };

  /**
    A variable is a dropdown of a label's values. Grafana asks for them
    with a function of its own, not PromQL.
  */
  testVariableListsLabelValues = {
    expr =
      (lib.head
        (render { metrics = "m"; } (
          board [ ]
          // {
            variables = [
              {
                name = "host";
                title = "Host";
                metric = "up";
                label = "instance";
              }
            ];
          }
        )).templating.list
      ).query;

    expected = "label_values(up, instance)";
  };

  /**
    A label that opens a board is a link on its column, carrying the
    row's value to that board's variable.
  */
  testTableLabelOpensBoard = {
    expr =
      (lib.head
        (lib.head
          (lib.head
            (render { metrics = "m"; } (board [
              (table {
                title = "t";

                labels = [
                  {
                    name = "instance";
                    title = "Host";

                    opens = {
                      board = "host";
                      variable = "host";
                    };
                  }
                ];

                values = [
                  {
                    expr = "up";
                    title = "Up";
                  }
                ];
              })
            ])).panels
          ).fieldConfig.overrides
        ).properties
      ).value;

    expected = [
      {
        title = "Open \${__value.text}";
        url = "/d/host?var-host=\${__value.raw}&\${__url_time_range}";
      }
    ];
  };
}
