# One repository, across every session in it: how much went to it, and
# what Claude tried there that failed or wasn't allowed, which is what
# its guidance for that repository is missing.
{
  lib,
  root,
  define,
  ...
}:

let
  dashboards = root;
  inherit (dashboards) claude;
  inherit (claude.vars) boards folder listed;
  inherit (dashboards.lib) timeseries;

  inherit
    (claude.lib.within {
      metrics = ''vcs_owner_name="$owner", vcs_repository_name="$repository"'';
      events = ''vcs.owner.name:="$owner" vcs.repository.name:="$repository"'';
      spans = ''"span_attr:vcs.owner.name":="$owner" "span_attr:vcs.repository.name":="$repository"'';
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

        # Two owners may each have a repository of one name.
        variables = [
          {
            name = "owner";
            title = "Owner";
            metric = listed;
            label = "vcs_owner_name";
          }
          {
            name = "repository";
            title = "Repository";
            metric = ''${listed}{vcs_owner_name="$owner"}'';
            label = "vcs_repository_name";
          }
        ];

        rows = [
          {
            panels = [
              (panels.prompts // { width = 4; })
              (panels.sessions // { width = 4; })
              (panels.commits // { width = 4; })
              (panels.tokens // { width = 4; })
              panels.working
            ];
          }

          {
            title = "Effort";

            panels = [
              panels.worked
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

            panels = [
              # All of them are in this repository.
              (
                panels.latest
                // {
                  labels = lib.filter (label: label.name != "repository") panels.latest.labels;
                }
              )
            ];
          }
        ];
      })
    ];
  };
}
