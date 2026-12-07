{ lib, root, ... }:

let
  inherit (root.lib)
    links
    logs
    pie
    render
    stat
    table
    traces
    ;

  board = panels: {
    name = "board";
    title = "Board";
    refresh = "30s";
    period = "6h";
    tags = [ ];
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
      (render
        {
          metrics = "m";
          logs = "l";
        }
        (board [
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
        ])
      ).panels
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
        (render
          {
            metrics = "m";
            logs = "l";
          }
          (board [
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
          ])
        ).panels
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
        (render
          {
            metrics = "m";
            logs = "l";
          }
          (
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
          )
        ).templating.list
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
            (render
              {
                metrics = "m";
                logs = "l";
              }
              (board [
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
              ])
            ).panels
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

  /**
    A link can carry what this board's variables are chosen as to the
    board it opens.
  */
  testTableLinkKeepsVariables = {
    expr =
      (lib.head
        (lib.head
          (lib.head
            (render
              {
                metrics = "m";
                logs = "l";
              }
              (board [
                (table {
                  title = "t";

                  labels = [
                    {
                      name = "id";
                      title = "Unit";

                      opens = {
                        board = "unit";
                        variable = "unit";
                        keeps = [ "host" ];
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
              ])
            ).panels
          ).fieldConfig.overrides
        ).properties
      ).value;

    expected = [
      {
        title = "Open \${__value.text}";
        url = "/d/unit?var-unit=\${__value.raw}&\${host:queryparam}&\${__url_time_range}";
      }
    ];
  };

  /**
    A table of what the logs count names its columns as the query does:
    the fields it is by, then each number, the largest of the first on
    top.
  */
  testLogsTableShowsLabelsThenNumbers = {
    expr =
      let
        panel =
          lib.head
            (render
              {
                metrics = "m";
                logs = "l";
              }
              (board [
                (logs.table {
                  title = "t";
                  query = "* | stats by (tool) count() calls, count() if (failed:*) failed";

                  labels = [
                    {
                      name = "tool";
                      title = "Tool";
                    }
                  ];

                  values = [
                    {
                      name = "calls";
                      title = "Calls";
                    }
                    {
                      name = "failed";
                      title = "Failed";
                    }
                  ];
                })
              ])
            ).panels;

        named = id: (lib.findFirst (step: step.id == id) null panel.transformations).options;
      in
      {
        inherit (panel.datasource) uid;
        kept = (named "filterFieldsByName").include.names;
        titles = (named "organize").renameByName;
        sort = (named "sortBy").sort;
      };

    expected = {
      uid = "l";

      kept = [
        "tool"
        "calls"
        "failed"
      ];

      titles = {
        tool = "Tool";
        calls = "Calls";
        failed = "Failed";
      };

      sort = [
        {
          field = "Calls";
          desc = true;
        }
      ];
    };
  };

  /**
    A table of what the spans count is asked of the spans, and a label
    holding a trace opens it: in Explore, from where the traces are
    shown one at a time.
  */
  testTracesTableOpensTheTrace = {
    expr =
      let
        panel =
          lib.head
            (render
              {
                metrics = "m";
                logs = "l";
                traces = "t";
                spans = "s";
              }
              (board [
                (traces.table {
                  title = "t";
                  query = "* | stats by (trace_id) max(duration) took";

                  labels = [
                    {
                      name = "trace_id";
                      title = "Trace";
                      trace = true;
                    }
                  ];

                  values = [
                    {
                      name = "took";
                      title = "Took";
                    }
                  ];
                })
              ])
            ).panels;

        linked = lib.findFirst (
          override: override.matcher.options == "Trace"
        ) null panel.fieldConfig.overrides;
        link = lib.head (lib.head linked.properties).value;
      in
      {
        inherit (panel.datasource) uid;
        explore = lib.hasPrefix "/explore?" link.url;
        cell = lib.hasInfix "\${__value.raw}" link.url;
        source = lib.hasInfix "%22uid%22%3A%22t%22" link.url;
      };

    expected = {
      uid = "s";
      explore = true;
      cell = true;
      source = true;
    };
  };

  /**
    A label of what the logs count can open another board, as one of a
    table of metrics does.
  */
  testLogsTableOpensABoard = {
    expr =
      let
        panel =
          lib.head
            (render
              {
                metrics = "m";
                logs = "l";
              }
              (board [
                (logs.table {
                  title = "t";
                  query = "* | stats by (session) count() prompts";

                  labels = [
                    {
                      name = "session";
                      title = "Session";

                      opens = {
                        board = "session";
                        variable = "id";
                      };
                    }
                  ];

                  values = [
                    {
                      name = "prompts";
                      title = "Prompts";
                    }
                  ];
                })
              ])
            ).panels;

        linked = lib.findFirst (
          override: override.matcher.options == "Session"
        ) null panel.fieldConfig.overrides;
      in
      map (link: link.url) (lib.head linked.properties).value;

    expected = [ "/d/session?var-id=\${__value.raw}&\${__url_time_range}" ];
  };

  /**
    A panel of logs has a link opening its query in Explore, over the
    same time, with what the board's variables are chosen as filled in.
  */
  testLogsPanelOpensExplore = {
    expr =
      let
        panel =
          lib.head
            (render
              {
                metrics = "m";
                logs = "l";
              }
              (
                board [
                  (logs.lines {
                    title = "t";
                    query = "host:$host error";
                  })
                ]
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
              )
            ).panels;
      in
      map (link: link.url) panel.links;

    expected = [
      "/explore?schemaVersion=1&panes=%7B%22logs%22%3A%7B%22datasource%22%3A%22l%22%2C%22queries%22%3A%5B%7B%22datasource%22%3A%7B%22type%22%3A%22victoriametrics-logs-datasource%22%2C%22uid%22%3A%22l%22%7D%2C%22expr%22%3A%22host%3A\${host:percentencode}%20error%22%2C%22refId%22%3A%22A%22%7D%5D%2C%22range%22%3A%7B%22from%22%3A%22\${__from}%22%2C%22to%22%3A%22\${__to}%22%7D%7D%7D"
    ];
  };

  /**
    A pie has a slice for each series, by its latest value.
  */
  testPieShowsTheLatestOfEachSeries = {
    expr =
      let
        panel =
          lib.head
            (render
              {
                metrics = "m";
                logs = "l";
              }
              (board [
                (pie {
                  title = "t";

                  series = [
                    {
                      expr = "sum by (owner) (spent)";
                      legend = "{{owner}}";
                    }
                  ];
                })
              ])
            ).panels;
      in
      {
        inherit (panel) type;
        targets = map (target: { inherit (target) expr instant legendFormat; }) panel.targets;
      };

    expected = {
      type = "piechart";

      targets = [
        {
          expr = "sum by (owner) (spent)";
          instant = true;
          legendFormat = "{{owner}}";
        }
      ];
    };
  };

  /**
    A histogram's buckets are put in order as numbers, and drawn over
    as names: 8 before 16 before 1024.
  */
  testHistogramOrdersBucketsAsNumbers = {
    expr =
      let
        panel =
          lib.head
            (render
              {
                metrics = "m";
                logs = "l";
                traces = "t";
                spans = "s";
              }
              (board [
                (traces.histogram {
                  title = "t";
                  query = "* | stats by (size) count() prompts";

                  bucket = {
                    name = "size";
                    title = "Size";
                  };

                  count = {
                    name = "prompts";
                    title = "Prompts";
                  };
                })
              ])
            ).panels;
      in
      {
        inherit (panel) type;
        over = panel.options.xField;

        steps = map (
          step:
          if step.id == "convertFieldType" then
            (lib.head step.options.conversions).destinationType
          else
            step.id
        ) panel.transformations;
      };

    expected = {
      type = "barchart";
      over = "Size";

      steps = [
        "labelsToFields"
        "merge"
        "filterFieldsByName"
        "number"
        "sortBy"
        "string"
        "organize"
      ];
    };
  };

  /**
    Links are one heading, side by side in the order given. What an
    address holds is escaped.
  */
  testLinksAreAMarkdownList = {
    expr =
      (lib.head
        (render { } (board [
          (links {
            title = "Boards";

            links = [
              {
                title = "DNS";
                url = "/d/dns";
              }
              {
                title = "VPN";
                url = "/d/vpn?a=1&b=2";
              }
            ];
          })
        ])).panels
      ).options.content;

    expected = ''<h2 style="display: flex; align-items: center; justify-content: center; gap: 0.5ch; height: 100%; margin: 0"><a href="/d/dns">DNS</a> · <a href="/d/vpn?a=1&amp;b=2">VPN</a></h2>'';
  };
}
