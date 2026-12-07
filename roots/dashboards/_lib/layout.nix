# Where panels go. A board says what to show and never where: panels fill
# rows from the left, and rows stack.
{ lib }:

let
  # How wide a row is.
  columns = 24;

  # How tall each kind of panel is. A row is as tall as its tallest.
  heights = {
    stat = 4;
    gauge = 4;
    bars = 8;
    pie = 12;
    table = 8;
    timeseries = 8;
    heatmap = 8;
    boards = 15;
    links = 2;
    alerts = 4;
    "logs.lines" = 12;
    "logs.records" = 10;
    "logs.table" = 8;
    "traces.table" = 8;
    "traces.stat" = 4;
    "traces.histogram" = 8;
    "traces.timeseries" = 8;
  };
in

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
).panels
