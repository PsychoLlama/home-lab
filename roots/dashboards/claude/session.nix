# One session, from its first prompt to its last: what it took, each turn
# of it, and all that was said.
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
              panels.time
              panels.commits
              panels.tokens
              panels.cost
            ];
          }

          {
            title = "Effort";

            panels = [
              panels.activity
              panels.spent
            ];
          }

          {
            title = "Turns";

            panels = [
              panels.turns
              (panels.tools // { width = 10; })
            ];
          }

          {
            panels = [
              panels.failed
              panels.blocked
            ];
          }

          {
            title = "Transcript";
            panels = [ panels.transcript ];
          }
        ];
      })
    ];
  };
}
