{ root, ... }:

let
  inherit (root.lib) layout stat table;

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
    Five into twenty-four leaves four over. They go to the first four, so
    no gap is left at the end of the row.
  */
  testSpreadsWhatDoesNotDivide = {
    expr = map (place: place.w) (places [
      {
        title = null;
        panels = map number [
          "a"
          "b"
          "c"
          "d"
          "e"
        ];
      }
    ]);

    expected = [
      5
      5
      5
      5
      4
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
                labels = [ ];

                values = [
                  {
                    expr = "up";
                    title = "Up";
                  }
                ];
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
}
