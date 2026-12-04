# Everything Claude did: how much of it there was, when, and which
# repositories it went to. Each repository and session opens a board of
# its own.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards) claude;
  inherit (claude.vars) boards folder repository;

  inherit (dashboards.lib)
    gauge
    heatmap
    logs
    pie
    table
    timeseries
    ;

  inherit (claude.lib.within { })
    total
    each
    events
    panels
    ;

  active = "active_time_seconds_total";
  tokens = "token_usage_tokens_total";
  commits = "commit_count_total";

  # Claude's own time, where it was spent.
  worked = ''type="cli", ${repository.known}'';

  # A number for each repository.
  apiece = expr: "sum by (${repository.by}) (${expr})";

  # Tokens it was sent: read from the cache, or paid for in full.
  sent = type: "sum(${total tokens ''type=~"${type}"''})";
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = boards.overview;
        title = "Overview";
        inherit folder;
        period = "7d";
        refresh = "1m";

        rows = [
          {
            panels = [
              panels.time
              panels.sessions
              panels.commits
              panels.tokens
              panels.cost
            ];
          }

          {
            panels = [
              # The hour it is where the board is read, wherever either of
              # us did anything in the five minutes before: a day's hours
              # are darker the more of each was spent at it.
              (heatmap {
                title = "Hours Active";
                step = "5m";
                column = "1d";

                expr = ''
                  hour(vector(time() - 1 + timezone_offset("$__timezone")))
                    and on () (sum(${each active ""}) > 0)
                '';
              })
            ];
          }

          {
            title = "Effort";

            panels = [
              (panels.activity // { width = 9; })
              (panels.spent // { width = 9; })

              (gauge {
                title = "Read From Cache";
                expr = "100 * ${sent "cacheRead"} / ${sent "cacheRead|cacheCreation|input"}";
                unit = "percent";
                decimals = 1;
                min = 0;
                max = 100;
                color = "red";

                thresholds = [
                  {
                    above = 50;
                    color = "yellow";
                  }
                  {
                    above = 80;
                    color = "green";
                  }
                ];
              })
            ];
          }

          {
            title = "Repositories";

            panels = [
              (pie {
                title = "Claude's Time by Owner";
                unit = "s";

                series = [
                  {
                    expr = "sum by (vcs_owner_name) (${total active worked})";
                    legend = "{{vcs_owner_name}}";
                  }
                ];
              })

              (pie {
                title = "Claude's Time";
                unit = "s";

                series = [
                  {
                    expr = apiece (total active worked);
                    inherit (repository) legend;
                  }
                ];
              })

              (pie {
                title = "Tokens";
                unit = "short";

                series = [
                  {
                    expr = apiece (total tokens repository.known);
                    inherit (repository) legend;
                  }
                ];
              })

              (pie {
                title = "Commits";
                decimals = 0;

                series = [
                  {
                    expr = apiece (total commits repository.known);
                    inherit (repository) legend;
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Claude's Time";
                unit = "s";
                stacked = true;
                step = "1h";

                series = [
                  {
                    expr = apiece (each active worked);
                    inherit (repository) legend;
                  }
                ];
              })

              (timeseries {
                title = "Tokens";
                unit = "short";
                stacked = true;
                step = "1h";

                series = [
                  {
                    expr = apiece (each tokens repository.known);
                    inherit (repository) legend;
                  }
                ];
              })

              (timeseries {
                title = "Commits";
                decimals = 0;
                stacked = true;
                step = "1h";

                series = [
                  {
                    expr = apiece (each commits repository.known);
                    inherit (repository) legend;
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (table {
                title = "Repositories";

                labels = [
                  {
                    name = "vcs_owner_name";
                    title = "Owner";
                  }
                  {
                    name = "vcs_repository_name";
                    title = "Repository";

                    opens = {
                      board = boards.repository;
                      variable = "repository";
                    };
                  }
                ];

                values = [
                  {
                    expr = apiece (total active ''type="user", ${repository.known}'');
                    title = "My Time";
                    unit = "s";
                  }
                  {
                    expr = apiece (total active worked);
                    title = "Claude's Time";
                    unit = "s";
                  }
                  {
                    expr = apiece (total tokens repository.known);
                    title = "Tokens";
                    unit = "short";
                  }
                  {
                    expr = apiece (total commits repository.known);
                    title = "Commits";
                  }
                  {
                    expr = apiece (total "session_count_total" repository.known);
                    title = "Sessions";
                  }
                ];
              })
            ];
          }

          {
            title = "Tools";

            panels = [
              panels.tools

              # Where its guidance most needs work.
              (logs.table {
                title = "Trouble by Repository";

                query = ''
                  ${events "event.name:in(tool_result, tool_decision) vcs.repository.name:*"}
                    | stats by (vcs.repository.name)
                        count() if (event.name:=tool_result success:=false) failed,
                        count() if (event.name:=tool_decision decision:=reject) blocked,
                        count() if (event.name:=tool_result) calls
                '';

                labels = [
                  {
                    name = "vcs.repository.name";
                    title = "Repository";

                    opens = {
                      board = boards.repository;
                      variable = "repository";
                    };
                  }
                ];

                values = [
                  {
                    name = "failed";
                    title = "Failed";
                  }
                  {
                    name = "blocked";
                    title = "Blocked";
                  }
                  {
                    name = "calls";
                    title = "Calls";
                  }
                ];
              })
            ];
          }

          {
            title = "Sessions";
            panels = [ panels.latest ];
          }
        ];
      })
    ];
  };
}
