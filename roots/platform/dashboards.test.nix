{ lib, root, ... }:

let
  inherit (root.dashboards.lib)
    layout
    render
    stat
    table
    ;

  number =
    title:
    stat {
      inherit title;
      expr = "up";
    };

  places = rows: map (panel: panel.place) (layout rows);
in

{
  /**
    The usual row: nobody states a width, so everybody gets the same.
  */
  testSharesRowEvenly = {
    expr = places [
      {
        title = null;

        panels = [
          (number "a")
          (number "b")
          (number "c")
        ];
      }
    ];

    expected = [
      {
        x = 0;
        y = 0;
        w = 8;
        h = 4;
      }
      {
        x = 8;
        y = 0;
        w = 8;
        h = 4;
      }
      {
        x = 16;
        y = 0;
        w = 8;
        h = 4;
      }
    ];
  };

  /**
    A stated width is kept, and the rest split what it leaves.
  */
  testSharesWhatStatedWidthsLeave = {
    expr = map (place: place.w) (places [
      {
        title = null;

        panels = [
          (number "a" // { width = 12; })
          (number "b")
          (number "c")
        ];
      }
    ]);

    expected = [
      12
      6
      6
    ];
  };

  /**
    Rows stack by the height of their tallest panel, and a heading takes a
    line of its own above the row it names.
  */
  testStacksRowsUnderHeadings = {
    expr =
      map
        (panel: {
          inherit (panel) kind;
          inherit (panel.place) y h;
        })
        (layout [
          {
            title = null;

            panels = [
              (number "a")

              (table {
                title = "b";
                expr = "up";
                columns = [ ];
              })
            ];
          }
          {
            title = "Below";
            panels = [ (number "c") ];
          }
        ]);

    expected = [
      {
        kind = "stat";
        y = 0;
        h = 8;
      }
      {
        kind = "table";
        y = 0;
        h = 8;
      }
      {
        kind = "heading";
        y = 8;
        h = 1;
      }
      {
        kind = "stat";
        y = 9;
        h = 4;
      }
    ];
  };

  /**
    More than a row holds is a mistake, not something to wrap.
  */
  testRejectsRowTooWide = {
    expr = layout [
      {
        title = null;

        panels = [
          (number "a" // { width = 20; })
          (number "b" // { width = 8; })
        ];
      }
    ];

    expectedError.type = "ThrownError";
  };

  /**
    A table shows the columns asked for and no others, in the order given.
    Grafana wants that said twice: which to keep, then how to arrange them.
  */
  testTableKeepsOnlyItsColumns = {
    expr =
      (lib.head
        (render { metrics = "m"; } {
          name = "board";
          title = "Board";
          refresh = "30s";
          period = "6h";

          rows = [
            {
              title = null;

              panels = [
                (table {
                  title = "t";
                  expr = "up";

                  columns = [
                    {
                      field = "job";
                      title = "Job";
                    }
                    {
                      field = "Value";
                      title = "Up";
                    }
                  ];
                })
              ];
            }
          ];
        }).panels
      ).transformations;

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
    ];
  };
}
