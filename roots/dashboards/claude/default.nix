# Claude: what Claude Code reports of itself, from wherever it runs. Three
# boards over the same measures: everything, one repository, and one
# session. They are for looking back on how it was used, not for finding
# what is wrong with it.
#
# Its metrics are counted since they were last sent, not since it started:
# they are summed over time, never read as a rate.
#
# Only what can be measured is shown. My effort is prompts and sessions:
# how long I spent on either isn't known. Claude's is tokens, commits,
# tool calls and its time, which its traces break into what it spent
# generating, running tools and waiting to be allowed. What it cost is a
# number for the whole, to hold against a subscription, and is never
# broken down.
#
# A prompt is counted from the traces, where only mine start one. The
# logs call some of Claude's own prompts mine.
{ lib, root, ... }:

let
  dashboards = root;
  inherit (dashboards.claude.vars) boards;

  inherit (dashboards.lib)
    gauge
    logs
    pie
    stat
    timeseries
    traces
    ;
in

{
  vars = {
    # The folder the boards are filed under.
    folder = "Claude";

    # What each is tagged, for whatever lists them.
    tags = [ "claude" ];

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

      # What a link to its board chooses, from a series' labels.
      variables = {
        owner = "vcs_owner_name";
        repository = "vcs_repository_name";
      };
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
    within :: { metrics? :: String, events? :: String, spans? :: String, step? :: String } -> { total :: String -> String -> String, each :: String -> String -> String, events :: String -> String, panels :: { [String] :: Panel } }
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
      # came of it is an `interaction`, every request made for it an
      # `llm_request`, and a tool's run a `tool.execution`, after any
      # wait to be allowed it, `tool.blocked_on_user`.
      traced =
        filter:
        together " " [
          ''"resource_attr:service.name":="claude-code"''
          spans
          filter
        ];

      named = name: ''name:="claude_code.${name}"'';

      # A request of the conversation itself. Those of agents happen
      # inside a tool, and the rest beside it: a title, a suggestion.
      # Counting them too would count the same time twice.
      asking = ''${named "llm_request"} "span_attr:query_source_safe":~"^repl_main_thread"'';

      # Where Claude's time went, each summed from `unit`: a field
      # holding how long a span took.
      went = unit: ''
        sum(${unit}) if (${asking}) "Generating",
        sum(${unit}) if (${named "tool.execution"}) "Tools",
        sum(${unit}) if (${named "tool.blocked_on_user"}) "Permission"
      '';

      # An MCP tool is named `mcp_tool`, and which one only inside a
      # field of JSON. So is the command a shell was given.
      unpacked = ''
        | unpack_json from tool_parameters fields (full_command, mcp_server_name, mcp_tool_name)
        | format if (mcp_tool_name:*) "<mcp_server_name>/<mcp_tool_name>" as tool_name
      '';

      tokens = "token_usage_tokens_total";
      sent = type: "sum(${total tokens ''type=~"${type}"''})";
    in
    {
      inherit total each;
      events = logged;

      panels = {
        prompts = traces.stat {
          title = "Prompts";
          query = "${traced (named "interaction")} | stats count() prompts";
          decimals = 0;
        };

        sessions = stat {
          title = "Sessions";
          expr = "sum(${total "session_count_total" ""}) or vector(0)";
          decimals = 0;
        };

        commits = stat {
          title = "Commits";
          expr = "sum(${total "commit_count_total" ""}) or vector(0)";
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

        # Where Claude's time went. Requests and tools are timed by
        # themselves, and can run at once: an hour of each may have
        # been the same hour.
        worked = traces.timeseries {
          title = "Time Breakdown";
          unit = "s";
          stacked = true;
          inherit step;

          query = ''
            ${traced ""}
              | math duration / 1e9 as seconds
              | stats ${went "seconds"}
          '';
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

        # Which kind of model the tokens went to: `claude-opus-5-5` is
        # an `opus`, whatever its version.
        models = pie {
          title = "Tokens by Model";
          unit = "short";

          series = [
            {
              expr = ''sum by (class) (label_replace(${total tokens ""}, "class", "$1", "model", "claude-([a-z]+).*"))'';
              legend = "{{class}}";
            }
          ];
        };

        # Tokens it was sent: read from the cache, or paid for in full.
        cached = gauge {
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
        };

        commits-made = timeseries {
          title = "Commits";
          decimals = 0;
          stacked = true;
          inherit step;

          series = [
            {
              expr = "sum(${each "commit_count_total" ""}) or vector(0)";
              legend = "Commits";
            }
          ];
        };

        # How much I wrote at a time, in characters. Each bar holds
        # twice the range of the one before: most prompts are short,
        # and a few are very long.
        sizes = traces.histogram {
          title = "Prompt Sizes";

          query = ''
            ${traced (named "interaction")}
              | math 2 ^ floor(ln("span_attr:user_prompt_length") / ln(2)) as size
              | stats by (size) count() prompts
          '';

          bucket = {
            name = "size";
            title = "Characters, at least";
          };

          count = {
            name = "prompts";
            title = "Prompts";
          };
        };

        # A tool is blocked before it runs, by a rule or by me, and
        # fails after.
        tools = logs.table {
          title = "Tools";

          query = ''
            ${logged "event.name:in(tool_result, tool_decision)"}
              ${unpacked}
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

          query = ''
            ${logged "event.name:=tool_result success:=false"}
              ${unpacked}
              | format "<tool_input>" as input
              | format if (full_command:*) "<full_command>" as input
          '';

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
              name = "input";
              title = "Input";
            }
          ];
        };

        # What it wasn't allowed to do, and who said so: `config` is a
        # rule or the classifier, `user_abort` is me.
        blocked = logs.records {
          title = "Blocked";

          query = ''
            ${logged "event.name:=tool_decision decision:=reject"}
              ${unpacked}
              | format "<tool_parameters>" as input
              | format if (full_command:*) "<full_command>" as input
          '';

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
              name = "input";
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

        # Each prompt and what Claude did about it, opening the trace
        # of every request and tool in order. A request starts a trace
        # of its own when no prompt asked for it: those are left out.
        turns = traces.table {
          title = "Turns";

          query = ''
            ${traced ""}
              | math duration / 1e6 as ms, _time / 1e6 as at
              | stats by (trace_id)
                  max("span_attr:user_prompt") prompt,
                  min(at) if (${named "interaction"}) asked,
                  sum(ms) if (${named "interaction"}) took,
                  sum(ms) if (${asking}) generating,
                  sum(ms) if (${named "tool.execution"}) tools,
                  count() if (${asking}) requests,
                  count() if (${named "tool.execution"}) calls
              | filter prompt:*
              | math (generating default 0) as generating, (tools default 0) as tools
              | stats by (trace_id, prompt)
                  min(asked) asked,
                  sum(took) took,
                  sum(generating) generating,
                  sum(tools) tools,
                  sum(requests) requests,
                  sum(calls) calls
          '';

          labels = [
            {
              name = "prompt";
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
            {
              name = "generating";
              title = "Generating";
              unit = "ms";
            }
            {
              name = "tools";
              title = "Tools";
              unit = "ms";
            }
            {
              name = "requests";
              title = "Requests";
            }
            {
              name = "calls";
              title = "Tool Calls";
            }
          ];
        };

        # What was said, from the top: what was asked and what Claude
        # answered in the conversation itself, not what the agents and
        # summaries around it said. The traces don't keep its answers,
        # so this is read from the logs.
        transcript = logs.lines {
          title = "Transcript";
          limit = 1000;
          oldest = true;
          wrap = true;

          query = ''
            ${logged "(event.name:=user_prompt or (event.name:=assistant_response query_source:repl_main_thread*))"}
              | format if (event.name:=user_prompt) "❯ <prompt>" as _msg
              | format if (event.name:=assistant_response) "<response>" as _msg
              | fields _time, _msg, model
          '';
        };
      };
    };
}
