# One repository, across every session in it: how much went to it, and
# what Claude tried there that failed or wasn't allowed, which is what
# its guidance for that repository is missing.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards) claude;
  inherit (claude.vars) boards folder listed;
  inherit (dashboards.lib) timeseries;

  inherit
    (claude.lib.within {
      metrics = ''vcs_repository_name="$repository"'';
      events = ''vcs.repository.name:="$repository"'';
    })
    each
    panels
    ;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = boards.repository;
        title = "Repository";
        inherit folder;
        period = "7d";
        refresh = "1m";

        variables = [
          {
            name = "repository";
            title = "Repository";
            metric = listed;
            label = "vcs_repository_name";
          }
        ];

        rows = [
          {
            panels = [
              panels.time
              panels.sessions
              panels.commits
              panels.tokens
            ];
          }

          {
            title = "Effort";

            panels = [
              panels.activity
              panels.spent

              (timeseries {
                title = "Commits";
                decimals = 0;
                stacked = true;
                step = "1h";

                series = [
                  {
                    expr = "sum(${each "commit_count_total" ""})";
                    legend = "Commits";
                  }
                ];
              })
            ];
          }

          {
            title = "Tools";

            panels = [
              (panels.tools // { width = 10; })
              panels.blocked
            ];
          }

          {
            panels = [ panels.failed ];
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
