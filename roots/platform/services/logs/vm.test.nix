{
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services) collector ingest logs;
  inherit (logs.vars) port user;

  sent = "http://server:${toString ingest.vars.ports.ingest}";

  data-dir = "/srv/logs";

in

{
  tree = test.datacenter { } [
    (test.host { name = "server"; } [
      (logs.store { inherit data-dir; })
      ingest.unit
      collector.unit
      logs.ship

      # Nothing here alerts, or asks the logs anything.
      (rhizome.discard metrics.alert)
      (rhizome.discard logs.alert)
      (rhizome.discard logs.server)

      (nixos.module {
        networking.firewall.allowedTCPPorts = [ ingest.vars.ports.ingest ];
        systemd.tmpfiles.rules = [ "d ${data-dir} 0700 ${user} ${user}" ];
      })
    ])

    (test.host { name = "client"; } [
      collector.unit
      logs.ship

      # A unit that says how it writes its lines.
      (logs.parse {
        unit = "structured.service";
        format = "logfmt";

        fields = {
          level = "level";
          "who.name" = "name";
        };
      })
    ])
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

      with subtest("what a unit's lines say is found by field"):
        client.succeed("systemd-run --unit=structured --wait echo level=WRN name=somebody msg=kept-apart")
        server.wait_until_succeeds(found("kept-apart", within='level:=warn "who.name":=somebody'), timeout=120)

      with subtest("a line written some other way arrives as it is"):
        client.succeed("systemd-run --unit=structured --wait echo left-whole")
        server.wait_until_succeeds(found("left-whole"), timeout=120)
        server.fail(found("left-whole", within="level:*"))

      with subtest("the rest of the journal's fields are kept"):
        server.succeed(search("first-words") + " | grep --count '\"SYSLOG_IDENTIFIER\":\"greeter\"'")

      with subtest("a machine that sent nothing is told apart from one that did"):
        def entries(machine):
            stats = f'_time:30m {{_HOSTNAME="{machine}"}} | stats count() as entries | filter entries:0'
            query = shlex.quote("query=" + stats)
            return f"curl --fail --silent localhost:${toString port}/select/logsql/stats_query --data-urlencode {query}"

        server.succeed(entries("nobody") + " | grep --count '\"entries\"'")
        server.fail(entries("client") + " | grep --count '\"entries\"'")

      with subtest("whoever can send can't read"):
        client.fail("curl --fail --silent ${sent}/select/logsql/query --data-urlencode query=anything")

      with subtest("keeps the logs where it was told to"):
        server.succeed("test -d ${data-dir}/partitions")

      with subtest("what was logged while the server was down arrives once it is back"):
        server.systemctl("stop victorialogs.service")
        client.succeed("logger --tag greeter said-to-nobody")

        # Long enough to have tried, and failed, several times.
        client.sleep(30)
        client.succeed("logger --tag greeter said-while-retrying")

        server.systemctl("start victorialogs.service")
        server.wait_until_succeeds(found("said-to-nobody"), timeout=600)
        server.wait_until_succeeds(found("said-while-retrying"), timeout=120)

      with subtest("and arrives once"):
        assert server.succeed(found("said-to-nobody")).strip() == "1"
        assert server.succeed(found("first-words")).strip() == "1"
    '';
}
