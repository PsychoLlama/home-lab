# One session, from its first prompt to its last: what it took, each turn
# of it, and what was said.
{ root, define, ... }:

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
      metrics = ''session_id="$session"'';
      events = ''session.id:="$session"'';
      spans = ''"span_attr:session.id":="$session"'';

      # A session is hours at most.
      step = "5m";
    })
    panels
    ;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = boards.session;
        title = "Session";
        inherit folder tags;
        period = "7d";
        refresh = "1m";

        variables = [
          {
            name = "session";
            title = "Session";
            metric = listed;
            label = "session_id";
          }
        ];

        rows = [
          {
            panels = [
              panels.prompts
              panels.commits
              panels.tokens
              panels.cost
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
            title = "Turns";
            panels = [ panels.turns ];
          }

          {
            panels = [ panels.transcript ];
          }

          {
            title = "Tools";

            panels = [
              (panels.tools // { width = 8; })
              panels.failed
              panels.blocked
            ];
          }
        ];
      })
    ];
  };
}
