{
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services) logs;
  inherit (logs.vars) port user;

  data-dir = "/srv/logs";

in

{
  tree = test.datacenter { } [
    (test.host { name = "server"; } [
      (logs.store { inherit data-dir; })
      logs.ship

      # Nothing here scrapes, or alerts.
      (rhizome.discard metrics.scrape)
      (rhizome.discard logs.alert)

      (nixos.module {
        networking.firewall.allowedTCPPorts = [ port ];
        systemd.tmpfiles.rules = [ "d ${data-dir} 0700 ${user} ${user}" ];
      })
    ])

    (test.host { name = "client"; } [ logs.ship ])
  ];

  script =
    # python
    ''
      import shlex

      def search(expr):
          """A command running a LogsQL query, answered with a line of JSON for each entry found."""
          query = shlex.quote("query=" + expr)
          return f"curl --fail --silent localhost:${toString port}/select/logsql/query --data-urlencode {query}"

      def found(word, within=""):
          return f"{search(within + ' ' + word)} | grep --count {word}"

      start_all()
      server.wait_for_unit("victorialogs.service")
      client.wait_for_unit("multi-user.target")

      with subtest("a machine's journal reaches the server"):
        client.succeed("logger --tag greeter first-words")
        server.wait_until_succeeds(found("first-words"), timeout=120)

      with subtest("the server's own does too"):
        server.succeed("logger --tag greeter own-words")
        server.wait_until_succeeds(found("own-words"), timeout=120)

      with subtest("logs are found by machine and by unit"):
        client.succeed("systemd-run --unit=talker --wait echo from-a-unit")
        server.wait_until_succeeds(
          found("from-a-unit", within='{_HOSTNAME="client",_SYSTEMD_UNIT="talker.service"}'),
          timeout=120,
        )
        server.fail(found("from-a-unit", within='{_HOSTNAME="server"}'))

      with subtest("the rest of the journal's fields are kept"):
        server.succeed(search("first-words") + " | grep --count '\"SYSLOG_IDENTIFIER\":\"greeter\"'")

      with subtest("a machine that sent nothing is told apart from one that did"):
        def entries(machine):
            stats = f'_time:30m {{_HOSTNAME="{machine}"}} | stats count() as entries | filter entries:0'
            query = shlex.quote("query=" + stats)
            return f"curl --fail --silent localhost:${toString port}/select/logsql/stats_query --data-urlencode {query}"

        server.succeed(entries("nobody") + " | grep --count '\"entries\"'")
        server.fail(entries("client") + " | grep --count '\"entries\"'")

      with subtest("keeps the logs where it was told to"):
        server.succeed("test -d ${data-dir}/partitions")

      with subtest("what was logged while the server was down arrives once it is back"):
        server.systemctl("stop victorialogs.service")
        client.succeed("logger --tag greeter said-to-nobody")
        client.wait_until_succeeds(
          "systemctl show systemd-journal-upload --property=NRestarts | grep --invert-match --count '=0$'",
          timeout=120,
        )
        client.succeed("logger --tag greeter said-while-retrying")

        server.systemctl("start victorialogs.service")
        server.wait_until_succeeds(found("said-to-nobody"), timeout=600)
        server.wait_until_succeeds(found("said-while-retrying"), timeout=120)

      with subtest("and arrives once"):
        assert server.succeed(found("said-to-nobody")).strip() == "1"
        assert server.succeed(found("first-words")).strip() == "1"
    '';
}
