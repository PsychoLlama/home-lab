# One session, from its first prompt to its last: what it took, each turn
# of it, and what was said.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards) claude;
  inherit (claude.vars) boards folder listed;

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
        inherit folder;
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
              (panels.prompts // { width = 4; })
              (panels.commits // { width = 4; })
              (panels.tokens // { width = 4; })
              panels.working
              (panels.cost // { width = 4; })
            ];
          }

          {
            title = "Effort";

            panels = [
              panels.worked
              panels.spent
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
