# Dashboards: what the lab looks like from the outside. Whoever serves
# metrics knows which of them are worth looking at, so it says so here,
# beside its scrape job and its alerts.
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
  inherit (dashboards.vars) columns heights schema;
  inherit (dashboards.lib) layout panel;

  # What every panel takes.
  common = {
    title = t.str;

    # Columns it takes, of `vars.columns`. Panels that don't say share
    # what is left of the row.
    width = t.optional t.int;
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
      table = 8;
    };

    # The version of Grafana's dashboard JSON that `lib.render` writes.
    schema = 42;
  };

  # Where dashboards are shown. Whoever runs the server says so, and
  # whoever manages what is on it reads this to find it.
  server = define.fact {
    scope = datacenter.scope;

    type = {
      url = t.str;

      # The folder boards are filed under, by title, unless they name
      # another.
      folder = t.str;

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

      # The folder it is filed under, by title, when `server.folder`
      # isn't where it belongs.
      folder = t.optional t.str;

      # How far back it looks when opened, and how often it looks again.
      period = t.default t.str "6h";
      refresh = t.default t.str "30s";

      rows = t.list {
        # A heading above the row.
        title = t.optional t.str;

        # Made with `lib.stat` and the like.
        panels = t.list t.attrs;
      };
    };

    # A unit on several machines states its board on each.
    combine = entries: lib.unique (map (entry: entry.value) entries);
  };

  lib = {
    /**
      A panel showing one number: the latest value of a PromQL expression.

      `unit` is one of Grafana's: `bytes`, `reqps`, `dateTimeFromNow`.
      `values` says what to show instead of a number, and in what colour:
      `{ "0" = { text = "Down"; color = "red"; }; }`.

      # Type

      ```
      stat :: { title :: String, expr :: String, width? :: Int, unit? :: String, decimals? :: Int, color? :: String, values? :: { [String] :: { text :: String, color? :: String } } } -> Panel
      ```
    */
    stat = panel "stat" {
      expr = t.str;
      unit = t.optional t.str;
      decimals = t.optional t.int;
      color = t.optional t.str;

      values = t.default (t.attrs-of {
        text = t.str;
        color = t.optional t.str;
      }) { };
    };

    /**
      A panel listing every series a PromQL expression returns, one to a
      row. `columns` are the only ones shown, in order: each is a label,
      or `Value` for the number.

      # Type

      ```
      table :: { title :: String, expr :: String, columns :: [{ field :: String, title :: String }], width? :: Int } -> Panel
      ```
    */
    table = panel "table" {
      expr = t.str;

      columns = t.list {
        field = t.str;
        title = t.str;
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
      others leave. A row with a `title` gets a heading above it.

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
                    w = if panel.width == null then share else panel.width;
                  in
                  {
                    x = across.x + w;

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

        # One query whose latest value is wanted, not its history.
        latest = expr: {
          datasource = metrics;
          inherit expr;
          instant = true;
          refId = "A";
        };

        kinds = {
          heading = panel: {
            type = "row";
            collapsed = false;
            panels = [ ];
          };

          stat = panel: {
            type = "stat";
            datasource = metrics;
            targets = [ (latest panel.expr) ];

            fieldConfig = {
              overrides = [ ];

              defaults =
                withoutNulls { inherit (panel) unit decimals; }
                // lib.optionalAttrs (panel.color != null) {
                  color = {
                    mode = "fixed";
                    fixedColor = panel.color;
                  };
                }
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
                if panel.color != null || lib.any (value: value.color != null) (lib.attrValues panel.values) then
                  "value"
                else
                  "none";

              graphMode = "none";
              textMode = "value";
              reduceOptions.calcs = [ "lastNotNull" ];
            };
          };

          table = panel: {
            type = "table";
            datasource = metrics;
            targets = [ (latest panel.expr // { format = "table"; }) ];

            transformations = [
              {
                id = "filterFieldsByName";
                options.include.names = map (column: column.field) panel.columns;
              }

              {
                id = "organize";

                options = {
                  indexByName = lib.listToAttrs (
                    lib.imap0 (index: column: lib.nameValuePair column.field index) panel.columns
                  );

                  renameByName = lib.listToAttrs (
                    map (column: lib.nameValuePair column.field column.title) panel.columns
                  );
                };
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
