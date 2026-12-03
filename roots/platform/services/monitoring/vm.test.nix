{ host, root, ... }:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services)
    collector
    host-metrics
    ingest
    logs
    monitoring
    notifications
    ;
  inherit (monitoring.vars) ports user;

  data-dir = "/srv/metrics";
  logs-dir = "/srv/logs";
  # Not there until the first run: only its parent is.
  archive-dir = "/srv/archive/metrics";
  topic = "alerts";

  # ntfy, without the proxy the lab reaches it through.
  ntfy = "http://localhost:2586";

  api = "http://localhost:${toString ports.metrics}";
  rules = "http://localhost:${toString ports.rules}";
in

{
  tree = test.datacenter { } [
    (test.host { name = "monitor"; } [
      (monitoring.unit { inherit data-dir archive-dir topic; })
      (notifications.server { url = ntfy; })

      # Every machine sends here, this one included.
      ingest.unit
      collector.unit
      (collector.remote true)

      # The logs, for the alerts that are read from them.
      (logs.store { data-dir = logs-dir; })
      logs.ship

      # Wrong from the start, so the test needn't wait.
      (metrics.alert {
        name = "always";
        expr = "vector(42)";
        "for" = "0s";
        summary = "the answer is {{ $value }}";
      })

      # A job kept for good, that nothing serves: its samples are written
      # by the test, a day late.
      (metrics.scrape {
        job = "sensor";
        host = "nowhere";
        address = "nowhere";
        port = 1;
        archive = true;
      })

      (nixos.module {
        services.ntfy-sh = {
          enable = true;
          settings = {
            base-url = ntfy;

            # The test asks every second whether an alert has arrived,
            # which ntfy would soon refuse, and Alertmanager with it.
            visitor-request-limit-exempt-hosts = "127.0.0.1,::1";
          };
        };

        networking.firewall.allowedTCPPorts = [ ingest.vars.ports.ingest ];

        systemd.tmpfiles.rules = [
          "d ${data-dir} 0700 ${user} ${user}"
          "d ${logs-dir} 0700 ${logs.vars.user} ${logs.vars.user}"
          "d ${dirOf archive-dir} 0755 root root"
        ];
      })
    ])

    (test.host { name = "target"; } [
      host-metrics.unit
      collector.unit
    ])
  ];

  script =
    # python
    ''
      import json

      start_all()
      monitor.wait_for_unit("victoriametrics.service")
      target.wait_for_unit("prometheus-node-exporter.service")

      with subtest("keeps what the datacenter's machines send"):
        monitor.wait_until_succeeds(
          "curl --fail --silent ${api}/api/v1/query --data-urlencode 'query=up{job=\"node\",instance=\"target\"} == 1'"
          " | grep -q target",
          timeout=180,
        )

      with subtest("keeps its history where it was told to"):
        monitor.succeed("test -d ${data-dir}/data")

      with subtest("tells the notifications server what is wrong"):
        monitor.wait_until_succeeds(
          "curl --fail --silent '${ntfy}/${topic}/json?poll=1' | grep -q 'the answer is 42'",
          timeout=300,
        )

      with subtest("names the alert, and says nothing it wasn't told"):
        alert = monitor.succeed("curl --fail --silent '${ntfy}/${topic}/json?poll=1' | grep 'the answer is 42' | head -n 1")
        notification = json.loads(alert)
        assert notification["title"] == "always", notification
        assert notification["message"] == "the answer is 42", notification

      with subtest("notices a scrape that fails"):
        monitor.wait_until_succeeds(
          "curl --fail --silent ${rules}/api/v1/alerts | grep scrape-failing | grep -q nowhere",
          timeout=180,
        )

      with subtest("answers for the rules, as Grafana asks for them"):
        monitor.succeed("curl --fail --silent ${api}/api/v1/rules | grep -q scrape-failing")

      with subtest("tells it what the logs say is wrong"):
        monitor.succeed("echo 'Out of memory: Killed process 1 (pretend)' > /dev/kmsg")
        monitor.wait_until_succeeds(
          "curl --fail --silent '${ntfy}/${topic}/json?poll=1' | grep --count 'killed a process on monitor'",
          timeout=300,
        )

      with subtest("archives a day once it is over"):
        monitor.succeed(
          "echo \"temperature{job=\\\"sensor\\\",instance=\\\"nowhere\\\"} 21.5 $(date --utc --date=yesterday +%s)000\""
          " | curl --fail --silent --data-binary @- ${api}/api/v1/import/prometheus",
        )
        monitor.wait_until_succeeds(
          "curl --fail --silent ${api}/api/v1/export --data-urlencode 'match[]=temperature' | grep -q 21.5"
        )

        monitor.succeed("systemctl start metrics-archive.service")
        file = monitor.succeed("echo -n ${archive-dir}/sensor/$(date --utc --date=yesterday +%Y/%F).jsonl")
        series = json.loads(monitor.succeed(f"cat {file}"))
        assert series["metric"]["__name__"] == "temperature", series
        assert series["values"] == [21.5], series

      with subtest("leaves out days with nothing recorded, and today"):
        assert monitor.succeed("find ${archive-dir} -type f").strip() == file
        assert monitor.succeed("find ${archive-dir} -type d -empty").strip() == ""

      with subtest("writes earlier days again when asked"):
        monitor.succeed(f"echo stale > {file}")
        monitor.succeed("metrics-archive")
        assert monitor.succeed(f"cat {file}").strip() == "stale"

        monitor.succeed("metrics-archive --since $(date --utc --date='3 days ago' +%F)")
        assert json.loads(monitor.succeed(f"cat {file}"))["values"] == [21.5]
    '';
}
