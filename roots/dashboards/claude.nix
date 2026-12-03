# Claude: what Claude Code reports of itself, from wherever it runs. What
# it cost, when it was at work, what it was asked and what it said.
#
# Its metrics are counted since they were last sent, not since it started:
# they are summed over time, never read as a rate.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib)
    bars
    gauge
    heatmap
    logs
    stat
    timeseries
    ;

  # One of its metrics, summed over `window`.
  over = window: metric: "sum_over_time(claude_code_${metric}[${window}])";

  # Over all the board looks back on, and over each bar of a chart.
  total = over "$__range";
  each = over "$__interval";

  cost = "cost_usage_USD_total";
  tokens = "token_usage_tokens_total";
  active = "active_time_seconds_total";
  lines = "lines_of_code_count_total";

  # What it writes to the logs, each an event with a name.
  event = name: ''service.name:="claude-code" event.name:=${name}'';

  # Tokens it was sent: read from the cache, or paid for in full.
  sent = type: "sum(${total ''${tokens}{type=~"${type}"}''})";
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "claude";
        title = "Claude";
        period = "7d";
        refresh = "1m";

        rows = [
          {
            panels = [
              (stat {
                title = "Cost";
                expr = "sum(${total cost})";
                unit = "currencyUSD";
                decimals = 2;
              })

              (stat {
                title = "Time Active";
                unit = "s";
                decimals = 1;

                series = [
                  {
                    expr = "sum(${total ''${active}{type="user"}''})";
                    legend = "Me";
                  }
                  {
                    expr = "sum(${total ''${active}{type="cli"}''})";
                    legend = "Claude";
                  }
                ];
              })

              (stat {
                title = "Sessions";
                expr = "sum(${total "session_count_total"})";
                decimals = 0;
              })

              (stat {
                title = "Commits";
                expr = "sum(${total "commit_count_total"})";
                decimals = 0;
              })

              (stat {
                title = "Lines";
                decimals = 0;

                series = [
                  {
                    expr = "sum(${total ''${lines}{type="added"}''})";
                    legend = "Added";
                    color = "green";
                  }
                  {
                    expr = "sum(${total ''${lines}{type="removed"}''})";
                    legend = "Removed";
                    color = "red";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              # The hour it is where the board is read, wherever either of
              # us did anything in the five minutes before: a day's hours
              # are darker the more of each was spent at it.
              (heatmap {
                title = "Hours Active";
                step = "5m";
                column = "1d";

                expr = ''
                  hour(vector(time() - 1 + timezone_offset("$__timezone")))
                    and on () (sum(${each active}) > 0)
                '';
              })
            ];
          }

          {
            title = "Cost";

            panels = [
              (timeseries {
                title = "Cost";
                unit = "currencyUSD";
                decimals = 2;
                stacked = true;
                step = "1h";
                width = 12;

                series = [
                  {
                    expr = "sum by (model) (${each cost})";
                    legend = "{{model}}";
                  }
                ];
              })

              (bars {
                title = "By Model";
                unit = "currencyUSD";
                decimals = 2;
                color = "blue";

                series = [
                  {
                    expr = "sort_desc(sum by (model) (${total cost}))";
                    legend = "{{model}}";
                  }
                ];
              })

              # What asked: the conversation, an agent it started, or the
              # chores around both.
              (bars {
                title = "By Source";
                unit = "currencyUSD";
                decimals = 2;
                color = "purple";

                series = [
                  {
                    expr = "sort_desc(sum by (query_source) (${total cost}))";
                    legend = "{{query_source}}";
                  }
                ];
              })
            ];
          }

          {
            title = "Tokens";

            panels = [
              (timeseries {
                title = "Tokens";
                unit = "short";
                stacked = true;
                step = "1h";
                width = 18;

                series = [
                  {
                    expr = "sum by (type) (${each tokens})";
                    legend = "{{type}}";
                  }
                ];
              })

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
            title = "Work";

            panels = [
              (timeseries {
                title = "Lines Changed";
                width = 8;
                decimals = 0;
                stacked = true;
                step = "1h";

                series = [
                  {
                    expr = "sum(${each ''${lines}{type="added"}''})";
                    legend = "Added";
                    color = "green";
                  }
                  {
                    expr = "sum(${each ''${lines}{type="removed"}''})";
                    legend = "Removed";
                    color = "red";
                  }
                ];
              })

              (bars {
                title = "Edits by Language";
                decimals = 0;
                color = "green";
                width = 6;

                series = [
                  {
                    expr = "sort_desc(sum by (language) (${total ''code_edit_tool_decision_total{decision="accept"}''}))";
                    legend = "{{language}}";
                  }
                ];
              })

              (logs.table {
                title = "Tools";
                width = 10;

                query = ''
                  ${event "tool_result"}
                    | stats by (tool_name)
                        count() calls,
                        count() if (success:=false) failed,
                        median(duration_ms) duration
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
                    name = "duration";
                    title = "Median";
                    unit = "ms";
                    decimals = 0;
                  }
                ];
              })
            ];
          }

          {
            title = "Prompts";

            panels = [
              # A prompt costs every request made until the next one. Only
              # the request says what it cost, and only the prompt what
              # was asked and when: they share an id.
              (logs.table {
                title = "Costliest";

                query = ''
                  service.name:="claude-code" event.name:in(api_request, user_prompt)
                    | math _time / 1e6 as at
                    | stats by (prompt.id)
                        sum(cost_usd) if (event.name:=api_request) cost,
                        count() if (event.name:=api_request) requests,
                        min(at) if (event.name:=user_prompt) asked,
                        max(prompt) prompt
                    | filter cost:>0 prompt:*
                    | sort by (cost desc)
                    | limit 25
                    | stats by (prompt.id, prompt)
                        sum(cost) cost,
                        sum(requests) requests,
                        min(asked) asked
                '';

                labels = [
                  {
                    name = "prompt";
                    title = "Prompt";
                  }
                ];

                values = [
                  {
                    name = "cost";
                    title = "Cost";
                    unit = "currencyUSD";
                    decimals = 2;
                  }
                  {
                    name = "requests";
                    title = "Requests";
                  }
                  {
                    name = "asked";
                    title = "Asked";
                    unit = "dateTimeFromNow";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              # What was said in the conversation itself, and not by the
              # agents and summaries around it.
              (logs.lines {
                title = "Conversation";
                limit = 200;

                query = ''
                  service.name:="claude-code"
                    (event.name:=user_prompt or (event.name:=assistant_response query_source:repl_main_thread*))
                    | format if (event.name:=user_prompt) "❯ <prompt>" as _msg
                    | format if (event.name:=assistant_response) "<response>" as _msg
                    | fields _time, _msg, session.id, model
                '';
              })
            ];
          }
        ];
      })
    ];
  };
}
