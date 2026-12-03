{
  lib,
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services)
    collector
    host-metrics
    ingest
    monitoring
    ;
  inherit (monitoring.vars) ports user;

  data-dir = "/srv/metrics";
  api = "http://localhost:${toString ports.metrics}";
  sent = "http://server:${toString ingest.vars.ports.ingest}";
in

{
  tree = test.datacenter { } [
    (test.host { name = "server"; } [
      ingest.unit
      collector.unit
      (collector.remote true)

      (monitoring.store {
        inherit data-dir;
        retention = "1d";
      })

      # Something that can't send for itself: the other machine's metrics,
      # fetched from it under another name.
      (metrics.scrape {
        job = "device";
        host = "thing";
        address = "client";
        port = host-metrics.vars.port;
      })

      # Nothing here alerts.
      (rhizome.discard metrics.alert)

      (nixos.module {
        networking.firewall.allowedTCPPorts = [ ingest.vars.ports.ingest ];
        systemd.tmpfiles.rules = [ "d ${data-dir} 0700 ${user} ${user}" ];
      })
    ])

    (test.host { name = "client"; } [
      host-metrics.unit
      collector.unit

      # Served to the server too, as a device would.
      (nixos.module {
        services.prometheus.exporters.node.listenAddress = lib.mkForce "0.0.0.0";
        networking.firewall.allowedTCPPorts = [ host-metrics.vars.port ];
      })
    ])
  ];

  script =
    # python
    ''
      import shlex

      def query(expr, at=""):
          """A command asking the server for the series `expr` returns, which fails when there are none."""
          return (
            f"curl --fail --silent ${api}/api/v1/query --data-urlencode {shlex.quote('query=' + expr)} {at}"
            " | grep --count '\"value\"'"
          )

      start_all()
      server.wait_for_unit("victoriametrics.service")
      server.wait_for_unit("vmauth.service")
      client.wait_for_unit("alloy.service")

      with subtest("a machine sends what it scrapes of itself, under its own name"):
        server.wait_until_succeeds(query('up{job="node",instance="client"} == 1'), timeout=180)
        server.wait_until_succeeds(query('node_load1{job="node",instance="client"}'))

      with subtest("only the machine asked to scrapes what can't send for itself"):
        server.wait_until_succeeds(query('up{job="device",instance="thing"} == 1'), timeout=180)
        client.fail("grep --count device /etc/alloy/metrics.alloy")

      with subtest("whoever can send can't read"):
        client.fail("curl --fail --silent ${sent}/api/v1/query --data-urlencode query=up")
        client.fail("curl --fail --silent ${sent}/metrics")

      with subtest("what was scraped while the server was away arrives once it is back"):
        server.systemctl("stop vmauth.service")
        stopped = int(client.succeed("date +%s"))
        client.sleep(90)
        started = int(client.succeed("date +%s"))
        server.systemctl("start vmauth.service")

        # Scraped every 15 seconds, of which none could be sent.
        missed = f'count_over_time(up{{job="node",instance="client"}}[{started - stopped}s]) >= 4'
        server.wait_until_succeeds(query(missed, at=f"--data-urlencode time={started}"), timeout=300)
    '';
}
