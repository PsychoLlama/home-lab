# Claude: what Claude Code reports of itself, from wherever it runs. Three
# boards over the same measures: everything, one repository, and one
# session. They are for looking back on how it was used, not for finding
# what is wrong with it.
#
# Its metrics are counted since they were last sent, not since it started:
# they are summed over time, never read as a rate.
#
# Effort is two things. Mine is sessions, prompts and the time I was at
# it. Claude's is its own time, tokens, commits and tool calls. What it
# cost is a number for the whole, to hold against a subscription, and is
# never broken down.
{ lib, root, ... }:

let
  dashboards = root;
  inherit (dashboards.claude.vars) boards;

  inherit (dashboards.lib)
    logs
    stat
    timeseries
    traces
    ;
in

{
  vars = {
    # The folder the boards are filed under.
    folder = "Claude";

    # Each board, by the name in its link.
    boards = {
      overview = "claude";
      repository = "claude-repository";
      session = "claude-session";
    };

    # The metric every dropdown lists its choices from.
    listed = "claude_code_token_usage_tokens_total";

    # A repository as a legend names it, and the labels that takes.
    repository = {
      by = "vcs_owner_name, vcs_repository_name";
      legend = "{{vcs_owner_name}}/{{vcs_repository_name}}";

      # Only what was done in a checkout says which.
      known = ''vcs_repository_name!=""'';
    };
  };

  /**
    Queries and panels about what Claude did, narrowed to some of it:
    one repository, one session, or with nothing given, all there is.
    Each of `metrics`, `events` and `spans` is a filter as that store
    takes one: label matchers, then LogsQL for the logs and the spans.
    `step` is how long each bar of a chart covers, at least.

    # Type

    ```
    within :: { metrics? :: String, events? :: String, spans? :: String, step? :: String } -> { total :: String -> String -> String, each :: String -> String -> String, events :: String -> String, span :: String -> String, panels :: { [String] :: Panel } }
    ```
  */
  lib.within =
    {
      metrics ? "",
      events ? "",
      spans ? "",
      step ? "1h",
    }:
    let
      together = separator: parts: lib.concatStringsSep separator (lib.filter (part: part != "") parts);

      # One of its metrics, with matchers of its own, summed over `window`.
      over =
        window: metric: matchers:
        "sum_over_time(claude_code_${metric}{${
          together ", " [
            matchers
            metrics
          ]
        }}[${window}])";

      # Over all the board looks back on, and over each bar of a chart.
      total = over "$__range";
      each = over "$__interval";

      # What it writes to the logs, each an event with a name.
      logged =
        filter:
        together " " [
          ''service.name:="claude-code"''
          events
          filter
        ];

      # What it traces, each a span with a name: a prompt and all that
      # came of it is an `interaction`.
      span =
        name:
        together " " [
          ''"resource_attr:service.name":="claude-code"''
          spans
          ''name:="claude_code.${name}"''
        ];

      active = "active_time_seconds_total";
      tokens = "token_usage_tokens_total";
    in
    {
      inherit total each span;
      events = logged;

      panels = {
        # Mine is the time I was typing or reading, and Claude's the
        # time it was at work.
        time = stat {
          title = "Time Active";
          unit = "s";
          decimals = 1;

          series = [
            {
              expr = "sum(${total active ''type="user"''})";
              legend = "Me";
            }
            {
              expr = "sum(${total active ''type="cli"''})";
              legend = "Claude";
            }
          ];
        };

        sessions = stat {
          title = "Sessions";
          expr = "sum(${total "session_count_total" ""})";
          decimals = 0;
        };

        commits = stat {
          title = "Commits";
          expr = "sum(${total "commit_count_total" ""})";
          decimals = 0;
        };

        tokens = stat {
          title = "Tokens";
          expr = "sum(${total tokens ""})";
          unit = "short";
        };

        # What the same use would have cost by the token.
        cost = stat {
          title = "Cost";
          expr = "sum(${total "cost_usage_USD_total" ""})";
          unit = "currencyUSD";
          decimals = 2;
        };

        activity = timeseries {
          title = "Time Active";
          unit = "s";
          stacked = true;
          inherit step;

          series = [
            {
              expr = "sum(${each active ''type="user"''})";
              legend = "Me";
            }
            {
              expr = "sum(${each active ''type="cli"''})";
              legend = "Claude";
            }
          ];
        };

        spent = timeseries {
          title = "Tokens";
          unit = "short";
          stacked = true;
          inherit step;

          series = [
            {
              expr = "sum by (type) (${each tokens ""})";
              legend = "{{type}}";
            }
          ];
        };

        # A tool is blocked before it runs, by a rule or by me, and
        # fails after.
        tools = logs.table {
          title = "Tools";

          query = ''
            ${logged "event.name:in(tool_result, tool_decision)"}
              | stats by (tool_name)
                  count() if (event.name:=tool_result) calls,
                  count() if (event.name:=tool_result success:=false) failed,
                  count() if (event.name:=tool_decision decision:=reject) blocked,
                  median(duration_ms) if (event.name:=tool_result) duration
          '';

          labels = [
            {
              name = "tool_name";
              title = "Tool";
            }
          ];

          values = [
            {
              name = "calls";
              title = "Calls";
            }
            {
              name = "failed";
              title = "Failed";
            }
            {
              name = "blocked";
              title = "Blocked";
            }
            {
              name = "duration";
              title = "Median";
              unit = "ms";
              decimals = 0;
            }
          ];
        };

        # What it tried that didn't work, and what it was told: where
        # its guidance is missing something.
        failed = logs.records {
          title = "Failed";
          query = logged "event.name:=tool_result success:=false";

          fields = [
            {
              name = "tool_name";
              title = "Tool";
            }
            {
              name = "error";
              title = "Error";
            }
            {
              name = "tool_input";
              title = "Input";
            }
          ];
        };

        # What it wasn't allowed to do, and who said so: `config` is a
        # rule or the classifier, `user_abort` is me.
        blocked = logs.records {
          title = "Blocked";
          query = logged "event.name:=tool_decision decision:=reject";

          fields = [
            {
              name = "tool_name";
              title = "Tool";
            }
            {
              name = "source";
              title = "By";
            }
            {
              name = "classifier_category";
              title = "Why";
            }
            {
              name = "tool_parameters";
              title = "Input";
            }
          ];
        };

        # The latest sessions, each under the title Claude gave it. Only
        # a prompt says when, and only the title's own request what it
        # was: the session's id is what they share.
        latest = logs.table {
          title = "Sessions";

          query = ''
            ${logged "(event.name:=user_prompt or (event.name:=assistant_response query_source:=generate_session_title))"}
              | unpack_json from response fields (title)
              | math _time / 1e6 as at
              | stats by (session.id)
                  min(at) started,
                  count() if (event.name:=user_prompt) prompts,
                  max(title) title,
                  max(vcs.repository.name) repository
              | sort by (started desc)
              | limit 50
              | stats by (session.id, title, repository)
                  min(started) started,
                  sum(prompts) prompts
          '';

          labels = [
            {
              name = "title";
              title = "Title";
            }
            {
              name = "repository";
              title = "Repository";
            }
            {
              name = "session.id";
              title = "Session";

              opens = {
                board = boards.session;
                variable = "session";
              };
            }
          ];

          values = [
            {
              name = "started";
              title = "Started";
              unit = "dateTimeFromNow";
            }
            {
              name = "prompts";
              title = "Prompts";
            }
          ];
        };

        # Each prompt and how long Claude was at it, opening the trace
        # of what it did: every request and tool, in order.
        turns = traces.table {
          title = "Turns";

          query = ''
            ${span "interaction"}
              | math _time / 1e6 as at
              | stats by (trace_id, "span_attr:user_prompt")
                  min(at) asked,
                  max("span_attr:interaction.duration_ms") took
          '';

          labels = [
            {
              name = "span_attr:user_prompt";
              title = "Prompt";
            }
            {
              name = "trace_id";
              title = "Trace";
              trace = true;
            }
          ];

          values = [
            {
              name = "asked";
              title = "Asked";
              unit = "dateTimeFromNow";
            }
            {
              name = "took";
              title = "Took";
              unit = "ms";
            }
          ];
        };

        # What was said, from the top: my prompts, the tools it used,
        # and its answers in the conversation itself, not those of the
        # agents and summaries around it.
        transcript = logs.lines {
          title = "Transcript";
          limit = 1000;
          oldest = true;
          wrap = true;

          query = ''
            ${logged "(event.name:=user_prompt or event.name:=tool_result or (event.name:=assistant_response query_source:repl_main_thread*))"}
              | format if (event.name:=user_prompt) "❯ <prompt>" as _msg
              | format if (event.name:=assistant_response) "<response>" as _msg
              | format if (event.name:=tool_result success:=true) "  ⚙ <tool_name> <tool_input>" as _msg
              | format if (event.name:=tool_result success:=false) "  ✗ <tool_name> <tool_input> → <error>" as _msg
              | fields _time, _msg, session.id, model
          '';
        };
      };
    };
}
