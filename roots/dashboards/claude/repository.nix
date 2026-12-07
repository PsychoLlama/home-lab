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
  inherit (claude.vars)
    boards
    folder
    listed
    tags
    ;
  inherit
    (claude.lib.within {
      metrics = ''vcs_owner_name="$owner", vcs_repository_name="$repository"'';
      events = ''vcs.owner.name:="$owner" vcs.repository.name:="$repository"'';
      spans = ''"span_attr:vcs.owner.name":="$owner" "span_attr:vcs.repository.name":="$repository"'';
    })
    panels
    ;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = boards.repository;
        title = "Repository";
        inherit folder tags;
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
              panels.prompts
              panels.sessions
              panels.commits
              panels.tokens
            ];
          }

          {
            title = "Effort";

            panels = [
              (panels.worked // { width = 9; })
              (panels.spent // { width = 9; })
              panels.models
            ];
          }

          {
            panels = [
              panels.commits-made
              panels.sizes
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
