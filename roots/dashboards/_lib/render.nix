# A board as Grafana stores it.
{ lib, layout }:

let
  # What Grafana calls each query on a panel, in order.
  letters = lib.stringToCharacters "ABCDEFGH";

  # The version of Grafana's dashboard JSON this writes.
  schema = 42;

  withoutNulls = lib.filterAttrs (_: value: value != null);
in

/**
  A board as the JSON Grafana stores, reading from the datasources
  given by `uid`.

  # Type

  ```
  render :: { metrics :: String, logs :: String, traces :: String, spans :: String } -> Board -> Attrs
  ```
*/
datasources: board:
let
  metrics = {
    type = "prometheus";
    uid = datasources.metrics;
  };

  logs = {
    type = "victoriametrics-logs-datasource";
    uid = datasources.logs;
  };

  # Spans answer LogsQL as logs do, a span to an entry.
  spans = {
    type = "victoriametrics-logs-datasource";
    uid = datasources.spans;
  };

  # A link opening the trace a cell names, in Explore: Grafana's own
  # view of one, over the time the board looks back on.
  trace =
    let
      panes = {
        trace = {
          datasource = datasources.traces;

          queries = [
            {
              refId = "A";
              query = "__trace__";

              datasource = {
                type = "jaeger";
                uid = datasources.traces;
              };
            }
          ];

          range = {
            from = "__from__";
            to = "__to__";
          };
        };
      };
    in
    {
      title = "Open trace";

      url =
        "/explore?schemaVersion=1&panes="
        +
          lib.replaceStrings [ "__trace__" "__from__" "__to__" ] [ "\${__value.raw}" "\${__from}" "\${__to}" ]
            (lib.escapeURL (lib.strings.toJSON panes));
    };

  # A link on a panel opening its LogsQL query in Explore, over the time
  # the board looks back on: to go on from what the panel found. What
  # the board's variables are chosen as is filled in.
  explore =
    query:
    let
      panes = {
        logs = {
          datasource = datasources.logs;

          queries = [
            {
              refId = "A";
              expr = query;
              datasource = logs;
            }
          ];

          range = {
            from = "__from__";
            to = "__to__";
          };
        };
      };

      chosen = map (variable: variable.name) board.variables;
    in
    {
      title = "Open in Explore";

      url =
        "/explore?schemaVersion=1&panes="
        +
          lib.replaceStrings
            (
              [
                "__from__"
                "__to__"
              ]
              ++ map (name: lib.escapeURL "$" + name) chosen
            )
            (
              [
                "\${__from}"
                "\${__to}"
              ]
              ++ map (name: "\${${name}:percentencode}") chosen
            )
            (lib.escapeURL (lib.strings.toJSON panes));
    };

  # A link opening another board, with the cell's value chosen for
  # one of its variables, over the same time. Other columns of the
  # row may choose for more of them, and what is chosen on this board
  # for others still.
  board-link = opens: {
    title = "Open \${__value.text}";

    url =
      "/d/${opens.board}?var-${opens.variable}=\${__value.raw}"
      + lib.concatStrings (
        lib.mapAttrsToList (
          variable: column: "&var-${variable}=\${__data.fields[\"${column}\"]}"
        ) opens.also
      )
      + lib.concatMapStrings (variable: "&\${${variable}:queryparam}") opens.keeps
      + "&\${__url_time_range}";
  };

  # A link from a series, choosing for each variable the value of one
  # of its labels.
  series-link = opens: {
    title = "Open \${__series.name}";

    url =
      "/d/${opens.board}?"
      + lib.concatStrings (
        lib.mapAttrsToList (variable: label: "var-${variable}=\${__field.labels.${label}}&") opens.variables
      )
      + "\${__url_time_range}";
  };

  # What draws series over time, whatever they were asked of.
  drawn =
    panel:
    withoutNulls { inherit (panel) unit decimals; }
    // {
      custom = lib.optionalAttrs panel.stacked {
        drawStyle = "bars";
        fillOpacity = 80;
        stacking.mode = "normal";
      };
    };

  # One LogsQL query ending in `stats`, asked of the spans: a series
  # for each number it counts.
  measured = type: extra: panel: [
    (
      {
        datasource = spans;
        expr = panel.query;
        queryType = type;
        refId = "A";
      }
      // extra
    )
  ];

  # A table of what a LogsQL query counts, asked of `source`.
  counted =
    source: panel:
    let
      shown = panel.labels ++ panel.values;
    in
    {
      type = "table";
      datasource = source;

      targets = [
        {
          datasource = source;
          expr = panel.query;
          queryType = "stats";
          refId = "A";
        }
      ];

      fieldConfig = {
        defaults = { };

        # A column is known by its title once it has been renamed.
        # Numbers are short, and leave the width to what they count.
        overrides =
          map (value: {
            matcher = {
              id = "byName";
              options = value.title;
            };

            properties = lib.mapAttrsToList (id: value: { inherit id value; }) (
              withoutNulls { inherit (value) unit decimals; } // { "custom.width" = 120; }
            );
          }) panel.values
          ++ map (label: {
            matcher = {
              id = "byName";
              options = label.title;
            };

            properties = [
              {
                id = "links";

                value =
                  lib.optional (label.trace or false) trace
                  ++ lib.optional (label.opens != null) (board-link label.opens);
              }
            ];
          }) (lib.filter (label: label.trace or false || label.opens != null) panel.labels);
      };

      # Every number arrives as a series of its own, named for what
      # it counts and labelled with the fields it is by. A column for
      # each of those, then the series side by side.
      transformations = [
        {
          id = "labelsToFields";

          options = {
            mode = "columns";
            valueLabel = "__name__";
          };
        }

        {
          id = "merge";
          options = { };
        }

        {
          id = "filterFieldsByName";
          options.include.names = map (column: column.name) shown;
        }

        {
          id = "organize";

          options = {
            indexByName = lib.listToAttrs (
              lib.imap0 (index: column: lib.nameValuePair column.name index) shown
            );

            renameByName = lib.listToAttrs (map (column: lib.nameValuePair column.name column.title) shown);
          };
        }

        {
          id = "sortBy";

          options.sort = [
            {
              field = (lib.head panel.values).title;
              desc = true;
            }
          ];
        }
      ];
    };

  # A query for each expression, named as Grafana names them.
  queries =
    extra: exprs:
    lib.imap0 (
      index: expr:
      {
        datasource = metrics;
        inherit expr;
        refId = lib.elemAt letters index;
      }
      // extra
    ) exprs;

  # A query for each series, under its legend.
  targets =
    extra: all:
    lib.zipListsWith (query: series: query // withoutNulls { legendFormat = series.legend; }) (queries
      extra
      (map (series: series.expr) all)
    ) all;

  # Only the latest value is wanted, not its history.
  latest = targets { instant = true; };

  # What a panel of numbers shows: its `expr`, or its `series`.
  shown =
    panel:
    lib.throwIf ((panel.expr == null) == (panel.series == [ ]))
      "dashboards: ${panel.title} takes `expr` or `series`, one of them"
      (
        if panel.expr == null then
          panel.series
        else
          [
            {
              inherit (panel) expr;
              legend = panel.label or null;
              color = null;
            }
          ]
      );

  # The colour of each series that chose one. Grafana knows a
  # series by what its legend came to.
  colors =
    all:
    map (series: {
      matcher = {
        id = "byName";
        options = series.legend;
      };

      properties = [
        {
          id = "color";

          value = {
            mode = "fixed";
            fixedColor = series.color;
          };
        }
      ];
    }) (lib.filter (series: series.color != null) all);

  # Thresholds as Grafana takes them: the colour to begin with, then
  # each one after.
  steps = base: thresholds: {
    mode = "absolute";

    steps = [
      {
        color = base;
        value = null;
      }
    ]
    ++ map (step: {
      inherit (step) color;
      value = step.above;
    }) thresholds;
  };

  # What a number looks like, for the panels that show one. Steps
  # are always stated: left out, Grafana turns everything red at 80.
  look =
    panel:
    withoutNulls { inherit (panel) unit decimals; }
    // (
      if panel.color != null && panel.thresholds == [ ] then
        {
          color = {
            mode = "fixed";
            fixedColor = panel.color;
          };
        }
      else
        {
          color.mode = "thresholds";

          thresholds = steps (if panel.color == null then "green" else panel.color) panel.thresholds;
        }
    );

  # In the middle of whatever holds it, both ways.
  links-style = "display: flex; align-items: center; justify-content: center; gap: 0.5ch; height: 100%; margin: 0";

  kinds = {
    heading = panel: {
      type = "row";
      collapsed = false;
      panels = [ ];
    };

    pie = panel: {
      type = "piechart";
      datasource = metrics;
      targets = latest (shown panel);

      fieldConfig = {
        defaults =
          withoutNulls { inherit (panel) unit decimals; }
          // lib.optionalAttrs (panel.opens != null) { links = [ (series-link panel.opens) ]; };

        overrides = colors (shown panel);
      };

      options = {
        pieType = "donut";
        reduceOptions.calcs = [ "lastNotNull" ];

        # Each slice is named under the chart, with what it came to
        # and what share of the whole that is. Beside it, a long name
        # is cut short.
        legend = {
          displayMode = "table";
          placement = "bottom";

          values = [
            "value"
            "percent"
          ];
        };

        tooltip.mode = "single";
      };
    };

    stat = panel: {
      type = "stat";
      datasource = metrics;
      targets = (if panel.trend then targets { } else latest) (shown panel);

      fieldConfig = {
        overrides = lib.optionals (panel.thresholds == [ ]) (colors (shown panel));

        defaults =
          look panel
          // lib.optionalAttrs (panel.values != { }) {
            mappings = [
              {
                type = "value";
                options = lib.mapAttrs (_: withoutNulls) panel.values;
              }
            ];
          };
      };

      options = {
        # Colour the number only when something chose a colour.
        colorMode =
          if
            panel.color != null
            || panel.thresholds != [ ]
            || lib.any (series: series.color != null) (shown panel)
            || lib.any (value: value.color != null) (lib.attrValues panel.values)
          then
            "value"
          else
            "none";

        graphMode = if panel.trend then "area" else "none";

        # Several numbers need their names. One has the title.
        textMode =
          if panel.label != null then
            "name"
          else if panel.expr == null then
            "value_and_name"
          else
            "value";

        reduceOptions.calcs = [ "lastNotNull" ];
      };
    };

    gauge = panel: {
      type = "gauge";
      datasource = metrics;
      targets = latest (shown panel);

      fieldConfig = {
        overrides = lib.optionals (panel.thresholds == [ ]) (colors (shown panel));
        defaults = look panel // {
          inherit (panel) min max;
        };
      };

      options.reduceOptions.calcs = [ "lastNotNull" ];
    };

    bars = panel: {
      type = "bargauge";
      datasource = metrics;
      targets = latest (shown panel);

      fieldConfig = {
        overrides = lib.optionals (panel.thresholds == [ ]) (colors (shown panel));
        defaults = look panel // withoutNulls { inherit (panel) min max; };
      };

      options = {
        orientation = "horizontal";
        displayMode = "gradient";
        reduceOptions.calcs = [ "lastNotNull" ];
      };
    };

    timeseries = panel: {
      type = "timeseries";
      datasource = metrics;
      targets = targets (withoutNulls { interval = panel.step; }) panel.series;

      fieldConfig = {
        overrides = colors panel.series;

        defaults =
          withoutNulls {
            inherit (panel)
              unit
              decimals
              min
              max
              ;
          }
          // lib.optionalAttrs (panel.thresholds != [ ]) {
            thresholds = steps "transparent" panel.thresholds;
          }
          // {
            custom =
              lib.optionalAttrs panel.stacked {
                drawStyle = "bars";
                fillOpacity = 80;
                stacking.mode = "normal";
              }
              // lib.optionalAttrs (panel.thresholds != [ ]) {
                thresholdsStyle.mode = "dashed";
              };
          };
      };

      options = {
        tooltip.mode = "multi";

        # History first, and what it has come to beside it.
        legend = {
          displayMode = "list";
          placement = "bottom";
          calcs = [ "lastNotNull" ];
        };
      };
    };

    heatmap = panel: {
      type = "heatmap";
      datasource = metrics;
      targets = queries { } [ panel.expr ];

      # Looked at every `step`, however long the board looks back, so
      # that a cell counts the same thing. Grafana asks Prometheus for
      # 11,000 points at most, and looks less often past that.
      interval = panel.step;
      maxDataPoints = 11000;

      options = {
        calculate = true;

        calculation = {
          xBuckets = {
            mode = "size";
            value = panel.column;
          };

          yBuckets = {
            mode = "size";
            value = "1";
          };
        };

        color = {
          mode = "scheme";
          scheme = "Oranges";
          steps = 64;
        };

        cellGap = 2;
        yAxis = withoutNulls { inherit (panel) unit; };
        legend.show = true;
      };
    };

    boards = panel: {
      type = "dashlist";

      # Only what the tags find, under the panel's title: no headings,
      # and no folder beside each.
      options = {
        showSearch = true;
        inherit (panel) tags;
        query = "";
        showStarred = false;
        showRecentlyViewed = false;
        showHeadings = false;
        showFolderNames = false;
        maxItems = 30;
        keepTime = false;
        includeVars = false;
      };
    };

    # One line in the middle of the panel, as a heading: large enough
    # to aim at. Nothing is drawn around it. Neither Markdown nor the
    # panel has a way to say where a line sits, so it is written as
    # HTML, and styled.
    links = panel: {
      type = "text";
      transparent = true;

      options = {
        mode = "html";

        content = ''<h2 style="${links-style}">${
          lib.concatMapStringsSep " · " (
            link: ''<a href="${lib.escapeXML link.url}">${lib.escapeXML link.title}</a>''
          ) panel.links
        }</h2>'';
      };
    };

    # Of every source: the lab keeps no rules in Grafana, so these are
    # vmalert's, which it lists through the metrics.
    alerts = panel: {
      type = "alertlist";

      options = {
        viewMode = "list";
        groupMode = "default";
        maxItems = 100;

        # By how much each matters: firing, then pending.
        sortOrder = 3;

        # Nothing is left out by name, label or board.
        alertName = "";
        alertInstanceLabelFilter = "";
        dashboardAlerts = false;

        # Rules with nothing wrong are left out.
        showInactiveAlerts = false;

        stateFilter = {
          firing = true;
          pending = true;
          recovering = true;
          normal = false;
          noData = true;
          error = true;
        };
      };
    };

    "logs.lines" = panel: {
      type = "logs";
      datasource = logs;
      links = [ (explore panel.query) ];

      targets = [
        {
          datasource = logs;
          expr = panel.query;
          queryType = "instant";
          maxLines = panel.limit;
          refId = "A";
        }
      ];

      # A line each, however long, unless asked to wrap: opening one
      # shows the rest.
      options = {
        showTime = true;
        wrapLogMessage = panel.wrap;
        enableLogDetails = true;
        sortOrder = if panel.oldest then "Ascending" else "Descending";
      };
    };

    "logs.records" =
      panel:
      let
        shown = [
          {
            name = "Time";
            title = "Time";
          }
        ]
        ++ panel.fields;
      in
      {
        type = "table";
        datasource = logs;

        # Explore is asked for whole entries.
        links = [ (explore panel.query) ];

        # Only the fields shown are asked for.
        targets = [
          {
            datasource = logs;
            expr = "${panel.query} | fields _time, ${
              lib.concatMapStringsSep ", " (field: field.name) panel.fields
            }";
            queryType = "instant";
            maxLines = panel.limit;
            refId = "A";
          }
        ];

        fieldConfig = {
          defaults = { };

          overrides = [
            {
              matcher = {
                id = "byName";
                options = "Time";
              };

              properties = [
                {
                  id = "custom.width";
                  value = 180;
                }
              ];
            }
          ];
        };

        # An entry arrives as a time, a line, and its fields folded
        # into one column. They are unfolded, a column each.
        transformations = [
          {
            id = "extractFields";

            options = {
              source = "labels";
              format = "json";
            };
          }

          {
            id = "filterFieldsByName";
            options.include.names = map (column: column.name) shown;
          }

          {
            id = "organize";

            options = {
              indexByName = lib.listToAttrs (
                lib.imap0 (index: column: lib.nameValuePair column.name index) shown
              );

              renameByName = lib.listToAttrs (map (column: lib.nameValuePair column.name column.title) shown);
            };
          }

          {
            id = "sortBy";

            options.sort = [
              {
                field = "Time";
                desc = true;
              }
            ];
          }
        ];
      };

    "logs.table" = panel: counted logs panel // { links = [ (explore panel.query) ]; };
    "traces.table" = counted spans;

    "traces.stat" = panel: {
      type = "stat";
      datasource = spans;
      targets = measured "stats" { } panel;
      fieldConfig.defaults = withoutNulls { inherit (panel) unit decimals; };

      options = {
        colorMode = "none";
        graphMode = "none";

        # Several numbers need their names. One has the title.
        textMode = "auto";
        reduceOptions.calcs = [ "lastNotNull" ];
      };
    };

    "traces.histogram" =
      panel:
      let
        shown = [
          panel.bucket
          panel.count
        ];
      in
      {
        type = "barchart";
        datasource = spans;
        targets = measured "stats" { } panel;

        fieldConfig = {
          # What fell in a bucket is counted: there are no halves.
          defaults = {
            decimals = 0;
            custom.fillOpacity = 80;
          };

          overrides = [ ];
        };

        # Each bucket arrives as a series of its own, labelled with
        # where it starts. A row for each, in order of that number,
        # which is then a name again: bars are drawn over names.
        transformations = [
          {
            id = "labelsToFields";

            options = {
              mode = "columns";
              valueLabel = "__name__";
            };
          }

          {
            id = "merge";
            options = { };
          }

          {
            id = "filterFieldsByName";
            options.include.names = map (column: column.name) shown;
          }

          {
            id = "convertFieldType";

            options.conversions = [
              {
                targetField = panel.bucket.name;
                destinationType = "number";
              }
            ];
          }

          {
            id = "sortBy";
            options.sort = [ { field = panel.bucket.name; } ];
          }

          {
            id = "convertFieldType";

            options.conversions = [
              {
                targetField = panel.bucket.name;
                destinationType = "string";
              }
            ];
          }

          {
            id = "organize";
            options.renameByName = lib.listToAttrs (
              map (column: lib.nameValuePair column.name column.title) shown
            );
          }
        ];

        options = {
          xField = panel.bucket.title;
          legend.showLegend = false;
          tooltip.mode = "single";
        };
      };

    "traces.timeseries" = panel: {
      type = "timeseries";
      datasource = spans;
      targets = measured "statsRange" (withoutNulls { inherit (panel) step; }) panel;
      fieldConfig.defaults = drawn panel;

      options = {
        tooltip.mode = "multi";

        # What is drawn is summed, so its legend says what it came to.
        legend = {
          displayMode = "list";
          placement = "bottom";
          calcs = [ "sum" ];
        };
      };
    };

    table =
      panel:
      let
        # Grafana calls a lone number `Value`, and several by the
        # query each came from.
        fields =
          if lib.length panel.values == 1 then
            [ "Value" ]
          else
            lib.imap0 (index: _: "Value #${lib.elemAt letters index}") panel.values;

        shown =
          map (label: {
            field = label.name;
            inherit (label) title;
          }) panel.labels
          ++ lib.zipListsWith (field: value: {
            inherit field;
            inherit (value) title;
          }) fields panel.values;
      in
      {
        type = "table";
        datasource = metrics;
        targets = queries {
          instant = true;
          format = "table";
        } (map (value: value.expr) panel.values);

        # A column is known by its title once it has been renamed.
        fieldConfig = {
          defaults = { };

          overrides =
            map (value: {
              matcher = {
                id = "byName";
                options = value.title;
              };

              properties = [
                {
                  id = "unit";
                  value = value.unit;
                }
              ];
            }) (lib.filter (value: value.unit != null) panel.values)
            ++ map (label: {
              matcher = {
                id = "byName";
                options = label.title;
              };

              properties = [
                {
                  id = "links";

                  value = [ (board-link label.opens) ];
                }
              ];
            }) (lib.filter (label: label.opens != null) panel.labels);
        };

        # Grafana wants the columns said twice: which to keep, then
        # how to arrange them.
        transformations =
          lib.optional (lib.length panel.values > 1) {
            id = "merge";
            options = { };
          }
          ++ [
            {
              id = "filterFieldsByName";
              options.include.names = map (column: column.field) shown;
            }

            {
              id = "organize";

              options = {
                indexByName = lib.listToAttrs (
                  lib.imap0 (index: column: lib.nameValuePair column.field index) shown
                );

                renameByName = lib.listToAttrs (map (column: lib.nameValuePair column.field column.title) shown);
              };
            }

            {
              id = "sortBy";
              options.sort = [ { field = (lib.head shown).title; } ];
            }
          ];
      };
  };
in
{
  uid = board.name;
  inherit (board) title tags refresh;
  schemaVersion = schema;

  time = {
    from = "now-${board.period}";
    to = "now";
  };

  templating.list = map (variable: rec {
    type = "query";
    inherit (variable) name;
    label = variable.title;
    datasource = metrics;
    query = "label_values(${variable.metric}, ${variable.label})";
    definition = query;

    # Look again whenever the board is opened, and list in order.
    refresh = 1;
    sort = 1;
  }) board.variables;

  panels = lib.imap1 (
    id: panel:
    kinds.${panel.kind} panel
    // {
      inherit id;
      inherit (panel) title;
      gridPos = panel.place;
    }
  ) (layout board.rows);
}
