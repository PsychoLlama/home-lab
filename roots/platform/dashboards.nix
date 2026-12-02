# Dashboards: what a datacenter looks like from the outside. This is how
# one is written down. Which to have is for the datacenter to say.
#
# They are managed apart from the machines, so changing one needs no
# deploy. A board says what to show and never where: panels fill rows
# from the left, and rows stack.
{
  lib,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  dashboards = self;
  inherit (root) datacenter;
  inherit (dashboards.vars)
    columns
    heights
    letters
    schema
    ;
  inherit (dashboards.lib) layout panel;

  # What every panel takes.
  common = {
    title = t.str;

    # Columns it takes, of `vars.columns`. Panels that don't say share
    # what is left of the row.
    width = t.optional t.int;
  };

  # One PromQL expression on a panel. `legend` names what it returns from
  # the labels, `{{code}}`, and `color` is the colour of a series so named.
  series = {
    expr = t.str;
    legend = t.optional t.str;
    color = t.optional t.str;
  };

  # What a panel showing numbers takes: `expr` for one, or `series` for
  # several, each under its legend. `unit` is one of Grafana's: `bytes`,
  # `reqps`, `percent`.
  number = {
    expr = t.optional t.str;
    series = t.default (t.list series) [ ];

    unit = t.optional t.str;
    decimals = t.optional t.int;

    # The colour of a number, and the colours it takes instead once it
    # is above each of `thresholds`. Without either it is plain. With
    # `thresholds`, a series' own colour is only for its line elsewhere.
    color = t.optional t.str;

    thresholds = t.default (t.list threshold) [ ];
  };

  # A value above which things are a different colour.
  threshold = {
    above = t.int;
    color = t.str;
  };

  withoutNulls = lib.filterAttrs (_: value: value != null);
in

{
  vars = {
    # How wide a row is.
    columns = 24;

    # How tall each kind of panel is. A row is as tall as its tallest.
    heights = {
      stat = 4;
      gauge = 4;
      bars = 8;
      table = 8;
      timeseries = 8;
    };

    # What Grafana calls each query on a panel, in order.
    letters = lib.stringToCharacters "ABCDEFGH";

    # The version of Grafana's dashboard JSON that `lib.render` writes.
    schema = 42;
  };

  # Where dashboards are shown. Whoever runs the server says so, and
  # whoever manages what is on it reads this to find it.
  server = define.fact {
    scope = datacenter.scope;

    type = {
      url = t.str;

      # The `uid` of each datasource panels read from.
      datasources.metrics = t.str;
    };
  };

  # One dashboard.
  board = define.collection {
    scope = datacenter.scope;

    type = {
      # What it is called in links: `/d/caddy`.
      name = t.str;

      title = t.str;

      # The folder it is filed under, by title, and the folders that one
      # is inside: `Nova/Services`. Without one it is filed under nothing.
      folder = t.optional t.str;

      # How far back it looks when opened, and how often it looks again.
      period = t.default t.str "6h";
      refresh = t.default t.str "30s";

      # Choices at the top of the board, each a dropdown of every value
      # `label` has on `metric`. Queries say `$name` for what is chosen.
      variables = t.default (t.list {
        name = t.str;
        title = t.str;
        metric = t.str;
        label = t.str;
      }) [ ];

      rows = t.list {
        # A heading above the row.
        title = t.optional t.str;

        # Made with `lib.stat` and the like.
        panels = t.list t.attrs;
      };
    };

  };

  lib = {
    /**
      A panel showing numbers, large: the latest value of `expr`, or of
      each of `series` beside its legend.

      `values` says what to show instead of a number, and in what colour:
      `{ "0" = { text = "Down"; color = "red"; }; }`. `label` shows the
      series' name instead, as a legend: `{{version}}`. `trend` draws the
      number's history behind it.

      # Type

      ```
      stat :: { title :: String, expr? :: String, series? :: [Series], width? :: Int, unit? :: String, decimals? :: Int, color? :: String, thresholds? :: [{ above :: Int, color :: String }], values? :: { [String] :: { text :: String, color? :: String } }, label? :: String, trend? :: Bool } -> Panel
      ```
    */
    stat = panel "stat" (
      number
      // {
        label = t.optional t.str;
        trend = t.default t.bool false;

        values = t.default (t.attrs-of {
          text = t.str;
          color = t.optional t.str;
        }) { };
      }
    );

    /**
      A panel showing numbers as a share of a range, `min` to `max`.

      # Type

      ```
      gauge :: { title :: String, expr? :: String, series? :: [Series], min :: Int, max :: Int, width? :: Int, unit? :: String, decimals? :: Int, color? :: String, thresholds? :: [{ above :: Int, color :: String }] } -> Panel
      ```
    */
    gauge = panel "gauge" (
      number
      // {
        min = t.int;
        max = t.int;
      }
    );

    /**
      A panel comparing numbers: a bar for each series, as long as its
      latest value.

      # Type

      ```
      bars :: { title :: String, expr? :: String, series? :: [Series], width? :: Int, unit? :: String, decimals? :: Int, min? :: Int, max? :: Int, color? :: String, thresholds? :: [{ above :: Int, color :: String }] } -> Panel
      ```
    */
    bars = panel "bars" (
      number
      // {
        min = t.optional t.int;
        max = t.optional t.int;
      }
    );

    /**
      A panel drawing PromQL expressions over time, a line for each series
      they return, with its latest value beside its name. `stacked` draws
      bars instead, one on another: for what is counted, not measured.
      `min` and `max` hold the axis still, for what has known ends.
      `thresholds` draws a line across at each value, in its colour: where
      it starts to matter.

      # Type

      ```
      timeseries :: { title :: String, series :: [Series], width? :: Int, unit? :: String, decimals? :: Int, min? :: Int, max? :: Int, stacked? :: Bool, thresholds? :: [{ above :: Int, color :: String }] } -> Panel
      ```
    */
    timeseries = panel "timeseries" {
      unit = t.optional t.str;
      decimals = t.optional t.int;
      min = t.optional t.int;
      max = t.optional t.int;
      stacked = t.default t.bool false;
      thresholds = t.default (t.list threshold) [ ];
      series = t.list series;
    };

    /**
      A panel listing what PromQL expressions return, a row for each set
      of labels. `labels` are the labels shown, and `values` the numbers
      beside them, each from an expression. Rows are sorted by the first
      column.

      Expressions must return the same labels to share a row: `sum by`
      the ones shown.

      A label with `opens` is a link: to another board, with the label's
      value chosen for one of that board's variables.

      # Type

      ```
      table :: { title :: String, labels :: [{ name :: String, title :: String, opens? :: { board :: String, variable :: String } }], values :: [{ expr :: String, title :: String, unit? :: String }], width? :: Int } -> Panel
      ```
    */
    table = panel "table" {
      labels = t.list {
        name = t.str;
        title = t.str;

        opens = t.optional {
          board = t.str;
          variable = t.str;
        };
      };

      values = t.list {
        expr = t.str;
        title = t.str;
        unit = t.optional t.str;
      };
    };

    /**
      A constructor for one kind of panel: checks what it is given against
      `type`, and marks the result with its kind.

      # Type

      ```
      panel :: String -> Record -> Attrs -> Panel
      ```
    */
    panel =
      kind: type: input:
      t.validate "dashboards.lib.${kind}" (t.from (common // type)) input // { inherit kind; };

    /**
      Where everything on a board goes, top to bottom. Each row's panels
      are placed left to right, those without a `width` sharing what the
      others leave, to the row's end. A row with a `title` gets a heading above it.

      Headings come back as `{ kind = "heading"; title; place; }`, and
      panels as themselves with a `place`. Throws when a row is too wide.

      # Type

      ```
      layout :: [{ title :: String | Null, panels :: [Panel] }] -> [Panel & { place :: { x :: Int, y :: Int, w :: Int, h :: Int } }]
      ```
    */
    layout =
      rows:
      (lib.foldl'
        (
          state: row:
          let
            claimed = lib.foldl' (
              sum: panel: sum + (if panel.width == null then 0 else panel.width)
            ) 0 row.panels;
            sharing = lib.count (panel: panel.width == null) row.panels;
            share = if sharing == 0 then 0 else (columns - claimed) / sharing;

            # What doesn't divide evenly goes to the first few, a column
            # each, so the row is filled to its end.
            spare = if sharing == 0 then 0 else lib.mod (columns - claimed) sharing;

            top = state.y + (if row.title == null then 0 else 1);
            height = lib.foldl' lib.max 0 (map (panel: heights.${panel.kind}) row.panels);

            heading = lib.optional (row.title != null) {
              kind = "heading";
              inherit (row) title;

              place = {
                x = 0;
                inherit (state) y;
                w = columns;
                h = 1;
              };
            };

            placed =
              (lib.foldl'
                (
                  across: panel:
                  let
                    w =
                      if panel.width != null then
                        panel.width
                      else if across.spare > 0 then
                        share + 1
                      else
                        share;
                  in
                  {
                    x = across.x + w;
                    spare = across.spare - (if panel.width == null then 1 else 0);

                    panels = across.panels ++ [
                      (
                        panel
                        // {
                          place = {
                            inherit (across) x;
                            y = top;
                            inherit w;
                            h = height;
                          };
                        }
                      )
                    ];
                  }
                )
                {
                  x = 0;
                  inherit spare;
                  panels = [ ];
                }
                row.panels
              ).panels;
          in
          lib.throwIf (claimed > columns || (sharing > 0 && share < 1))
            "dashboards: a row is ${toString columns} wide, but ${
              lib.concatMapStringsSep ", " (panel: panel.title) row.panels
            } need more"
            {
              y = top + height;
              panels = state.panels ++ heading ++ placed;
            }
        )
        {
          y = 0;
          panels = [ ];
        }
        rows
      ).panels;

    /**
      A board as the JSON Grafana stores, reading from the datasources
      given by `uid`.

      # Type

      ```
      render :: { metrics :: String } -> Board -> Attrs
      ```
    */
    render =
      datasources: board:
      let
        metrics = {
          type = "prometheus";
          uid = datasources.metrics;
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

        kinds = {
          heading = panel: {
            type = "row";
            collapsed = false;
            panels = [ ];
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
            targets = targets { } panel.series;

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

                        value = [
                          {
                            title = "Open \${__value.text}";
                            url = "/d/${label.opens.board}?var-${label.opens.variable}=\${__value.raw}&\${__url_time_range}";
                          }
                        ];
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
        inherit (board) title refresh;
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
      };
  };
}
