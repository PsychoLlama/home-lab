# The panels a board is made of, each a constructor that checks what it
# is given.
{ types }:

let
  t = types;

  # What every panel takes.
  common = {
    title = t.str;

    # Columns it takes, of the row's 24. Panels that don't say share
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
in

{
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
    A panel comparing numbers as shares of their sum: a slice for each
    series, as wide as its latest value, with what share that is.
    With `opens` a slice is a link to a board, each of `variables`
    chosen from one of the slice's labels.

    # Type

    ```
    pie :: { title :: String, expr? :: String, series? :: [Series], width? :: Int, unit? :: String, decimals? :: Int, opens? :: { board :: String, variables :: { [String] :: String } } } -> Panel
    ```
  */
  pie = panel "pie" {
    expr = t.optional t.str;
    series = t.default (t.list series) [ ];
    unit = t.optional t.str;
    decimals = t.optional t.int;

    opens = t.optional {
      board = t.str;
      variables = t.attrs-of t.str;
    };
  };

  /**
    A panel drawing PromQL expressions over time, a line for each series
    they return, with its latest value beside its name. `stacked` draws
    bars instead, one on another: for what is counted, not measured.
    `min` and `max` hold the axis still, for what has known ends.
    `thresholds` draws a line across at each value, in its colour: where
    it starts to matter. `step` is the least time between two points,
    `1h`, for what is summed over `$__interval`: a bar for each.

    # Type

    ```
    timeseries :: { title :: String, series :: [Series], width? :: Int, unit? :: String, decimals? :: Int, min? :: Int, max? :: Int, stacked? :: Bool, step? :: String, thresholds? :: [{ above :: Int, color :: String }] } -> Panel
    ```
  */
  timeseries = panel "timeseries" {
    step = t.optional t.str;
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
    value chosen for one of that board's variables. `also` chooses for
    more of them, each from another column of the row, by its title,
    and `keeps` for those this board has too, as they are chosen here.

    # Type

    ```
    table :: { title :: String, labels :: [{ name :: String, title :: String, opens? :: { board :: String, variable :: String, also? :: { [String] :: String }, keeps? :: [String] } }], values :: [{ expr :: String, title :: String, unit? :: String }], width? :: Int } -> Panel
    ```
  */
  table = panel "table" {
    labels = t.list {
      name = t.str;
      title = t.str;

      opens = t.optional {
        board = t.str;
        variable = t.str;
        also = t.default (t.attrs-of t.str) { };
        keeps = t.default (t.list t.str) [ ];
      };
    };

    values = t.list {
      expr = t.str;
      title = t.str;
      unit = t.optional t.str;
    };
  };

  /**
    A panel counting how often a PromQL expression has each value: a
    cell for each whole number, in each `column` of time, darker the
    more often `expr` was that number when looked at every `step`. For
    what happens at some hours and not others, `expr` being the hour.

    # Type

    ```
    heatmap :: { title :: String, expr :: String, step :: String, column :: String, width? :: Int, unit? :: String } -> Panel
    ```
  */
  heatmap = panel "heatmap" {
    expr = t.str;
    step = t.str;
    column = t.str;
    unit = t.optional t.str;
  };

  /**
    A panel listing the boards with every one of `tags`, by title, each
    a link to it.

    # Type

    ```
    boards :: { title :: String, tags :: [String], width? :: Int } -> Panel
    ```
  */
  boards = panel "boards" { tags = t.list t.str; };

  /**
    A panel of places to go: `links` side by side across the middle, in
    order, with nothing drawn around them. `url` is a path within
    Grafana, `/d/dns`, or an address elsewhere.

    # Type

    ```
    links :: { title :: String, links :: [{ title :: String, url :: String }], width? :: Int } -> Panel
    ```
  */
  links = panel "links" {
    links = t.list {
      title = t.str;
      url = t.str;
    };
  };

  /**
    A panel listing the alerts firing or about to, of every rule
    Grafana knows of. Each opens to its rule. Empty while all is well.

    # Type

    ```
    alerts :: { title :: String, width? :: Int } -> Panel
    ```
  */
  alerts = panel "alerts" { };

  logs = {
    /**
      A panel listing what a LogsQL query finds, newest first, a line
      for each `_msg`: at most `limit` of them. A line opens to show
      every field the query kept. `oldest` lists them the other way,
      to be read from the top as they were written, and `wrap` shows
      all of a long line.

      # Type

      ```
      logs.lines :: { title :: String, query :: String, limit? :: Int, oldest? :: Bool, wrap? :: Bool, width? :: Int } -> Panel
      ```
    */
    lines = panel "logs.lines" {
      query = t.str;
      limit = t.default t.int 100;
      oldest = t.default t.bool false;
      wrap = t.default t.bool false;
    };

    /**
      A panel listing what a LogsQL query finds, newest first, a row
      for each entry and a column for each of `fields`, after when it
      was: at most `limit` of them. For entries whose fields say more
      than their line does.

      # Type

      ```
      logs.records :: { title :: String, query :: String, fields :: [{ name :: String, title :: String }], limit? :: Int, width? :: Int } -> Panel
      ```
    */
    records = panel "logs.records" {
      query = t.str;
      limit = t.default t.int 100;

      fields = t.list {
        name = t.str;
        title = t.str;
      };
    };

    /**
      A panel listing what a LogsQL query counts: one ending in `stats
      by`, a row for each set of the fields it is by. `labels` are the
      fields shown, and `values` the numbers beside them, each named as
      `stats` names it. Rows are sorted by the first number, largest
      first.

      A label with `opens` is a link, as on `table`.

      # Type

      ```
      logs.table :: { title :: String, query :: String, labels :: [{ name :: String, title :: String, opens? :: { board :: String, variable :: String } }], values :: [{ name :: String, title :: String, unit? :: String, decimals? :: Int }], width? :: Int } -> Panel
      ```
    */
    table = panel "logs.table" {
      query = t.str;

      labels = t.list {
        name = t.str;
        title = t.str;

        opens = t.optional {
          board = t.str;
          variable = t.str;
          also = t.default (t.attrs-of t.str) { };
          keeps = t.default (t.list t.str) [ ];
        };
      };

      values = t.list {
        name = t.str;
        title = t.str;
        unit = t.optional t.str;
        decimals = t.optional t.int;
      };
    };
  };

  traces = {
    /**
      A panel showing what a LogsQL query counts of spans, large: one
      ending in `stats`, a number for each thing it counts, under the
      name `stats` gives it.

      # Type

      ```
      traces.stat :: { title :: String, query :: String, width? :: Int, unit? :: String, decimals? :: Int } -> Panel
      ```
    */
    stat = panel "traces.stat" {
      query = t.str;
      unit = t.optional t.str;
      decimals = t.optional t.int;
    };

    /**
      A panel showing how spans are spread over a number: a bar for
      each bucket of it, in order, as tall as what fell in. The query
      does the sorting into buckets: it ends in `stats by` the field
      named by `bucket`, a number each bucket starts at, and counts
      the field named by `count`.

      # Type

      ```
      traces.histogram :: { title :: String, query :: String, bucket :: { name :: String, title :: String }, count :: { name :: String, title :: String }, width? :: Int } -> Panel
      ```
    */
    histogram = panel "traces.histogram" {
      query = t.str;

      bucket = {
        name = t.str;
        title = t.str;
      };

      count = {
        name = t.str;
        title = t.str;
      };
    };

    /**
      A panel drawing what a LogsQL query counts of spans over time: one
      ending in `stats`, counted again for every `step`, a series for
      each number under the name `stats` gives it. `stacked` draws bars,
      one on another.

      # Type

      ```
      traces.timeseries :: { title :: String, query :: String, step :: String, width? :: Int, unit? :: String, decimals? :: Int, stacked? :: Bool } -> Panel
      ```
    */
    timeseries = panel "traces.timeseries" {
      query = t.str;
      step = t.str;
      unit = t.optional t.str;
      decimals = t.optional t.int;
      stacked = t.default t.bool false;
    };

    /**
      A panel listing what a LogsQL query counts of spans, as
      `logs.table` does of logs: a span is an entry, its attributes
      fields named `span_attr:…`, and what sent it `resource_attr:…`.
      A label with `trace` holds the id of one, and opens it.

      # Type

      ```
      traces.table :: { title :: String, query :: String, labels :: [{ name :: String, title :: String, trace? :: Bool, opens? :: { board :: String, variable :: String } }], values :: [{ name :: String, title :: String, unit? :: String, decimals? :: Int }], width? :: Int } -> Panel
      ```
    */
    table = panel "traces.table" {
      query = t.str;

      labels = t.list {
        name = t.str;
        title = t.str;
        trace = t.default t.bool false;

        opens = t.optional {
          board = t.str;
          variable = t.str;
          also = t.default (t.attrs-of t.str) { };
          keeps = t.default (t.list t.str) [ ];
        };
      };

      values = t.list {
        name = t.str;
        title = t.str;
        unit = t.optional t.str;
        decimals = t.optional t.int;
      };
    };
  };
}
