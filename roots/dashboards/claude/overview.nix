# Everything Claude did: how much of it there was, when, and which
# repositories it went to. Each repository and session opens a board of
# its own.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards) claude;

  inherit (claude.vars)
    boards
    folder
    repository
    tags
    ;

  inherit (dashboards.lib)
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

  tokens = "token_usage_tokens_total";
  commits = "commit_count_total";

  # A number for each repository.
  apiece = expr: "sum by (${repository.by}) (${expr})";

  # A slice or a row opens its repository.
  opens = {
    board = boards.repository;
    inherit (repository) variables;
  };
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = boards.overview;
        title = "Overview";
        inherit folder tags;
        period = "7d";
        refresh = "1m";

        rows = [
          {
            panels = [
              panels.prompts
              panels.sessions
              panels.commits
              panels.tokens
              panels.cached
              panels.cost
            ];
          }

          {
            panels = [
              # Tokens stand for activity: whatever Claude does, it
              # spends them.
              (timeseries {
                title = "Activity";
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
            ];
          }

          {
            title = "Effort";

            panels = [
              panels.worked
              panels.spent
              panels.sizes
            ];
          }

          {
            title = "Repositories";

            panels = [
              (pie {
                title = "Tokens";
                unit = "short";
                inherit opens;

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
                inherit opens;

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
                title = "Commits";
                decimals = 0;
                stacked = true;
                step = "1h";
                width = 10;

                series = [
                  {
                    expr = apiece (each commits repository.known);
                    inherit (repository) legend;
                  }
                ];
              })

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
                      also.owner = "Owner";
                    };
                  }
                ];

                values = [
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
                    | stats by (vcs.owner.name, vcs.repository.name)
                        count() if (event.name:=tool_result success:=false) failed,
                        count() if (event.name:=tool_decision decision:=reject) blocked,
                        count() if (event.name:=tool_result) calls
                '';

                labels = [
                  {
                    name = "vcs.owner.name";
                    title = "Owner";
                  }
                  {
                    name = "vcs.repository.name";
                    title = "Repository";

                    opens = {
                      board = boards.repository;
                      variable = "repository";
                      also.owner = "Owner";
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
