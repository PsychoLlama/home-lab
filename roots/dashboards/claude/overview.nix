# Everything Claude did: how much of it there was, when, and which
# repositories it went to. Choosing an owner narrows all of it to theirs,
# and each repository and session opens a board of its own.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards) claude;

  inherit (claude.vars)
    boards
    folder
    listed
    repository
    ;

  inherit (dashboards.lib)
    gauge
    logs
    pie
    table
    timeseries
    ;

  inherit
    (claude.lib.within {
      metrics = ''vcs_owner_name=~"$owner"'';
      events = ''vcs.owner.name:~"$owner"'';
      spans = ''"span_attr:vcs.owner.name":~"$owner"'';
    })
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

        variables = [
          {
            name = "owner";
            title = "Owner";
            metric = listed;
            label = "vcs_owner_name";
            all = true;
          }
        ];

        rows = [
          {
            panels = [
              (panels.prompts // { width = 3; })
              (panels.sessions // { width = 3; })
              (panels.commits // { width = 3; })
              (panels.tokens // { width = 4; })
              panels.working
              (panels.cost // { width = 4; })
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
              (panels.worked // { width = 9; })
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
              # Whose it went to. A slice narrows the board to its owner,
              # and the charts beside it to their repositories.
              (pie {
                title = "Tokens by Owner";
                unit = "short";

                opens = {
                  board = boards.overview;
                  variables.owner = "vcs_owner_name";
                };

                series = [
                  {
                    expr = "sum by (vcs_owner_name) (${total tokens repository.known})";
                    legend = "{{vcs_owner_name}}";
                  }
                ];
              })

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
