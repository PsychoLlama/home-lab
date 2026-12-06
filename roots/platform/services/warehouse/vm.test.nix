{
  pkgs,
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services) host-metrics warehouse;
  inherit (warehouse.vars) database;

  data-dir = "/srv/warehouse";
  archive-dir = "/srv/archive/metrics";

  # A day of a job, as VictoriaMetrics exports it: two hours of one
  # series, with a sample that went missing, and an hour of another.
  day = "2026-01-02";

  file =
    values:
    pkgs.writeText "${day}.jsonl" ''
      {"metric":{"__name__":"temperature","job":"sensor","instance":"attic"},"values":[${values}],"timestamps":[1767312000000,1767313800000,1767315000000,1767315600000]}
      {"metric":{"__name__":"up","job":"sensor","instance":"a \"quoted\" name, with a comma"},"values":[1],"timestamps":[1767312000000]}
    '';
in

{
  tree = test.datacenter { } [
    (test.host { name = "server"; } [
      (warehouse.store {
        inherit data-dir;
        readers = [ "reader" ];
      })

      (warehouse.metrics { dir = archive-dir; })

      # Nothing here checks the alerts.
      (rhizome.discard metrics.alert)

      (nixos.module {
        users = {
          groups.reader = { };

          users = {
            reader = {
              isSystemUser = true;
              group = "reader";
            };

            # Nobody the warehouse knows.
            stranger = {
              isSystemUser = true;
              group = "reader";
            };
          };
        };

        systemd.tmpfiles.rules = [
          "d ${data-dir} 0700 postgres postgres"
          "d ${archive-dir}/sensor/2026 0755 root root"
        ];
      })
    ])
  ];

  script =
    # python
    ''
      server.wait_for_unit("postgresql.target")
      server.wait_for_unit("multi-user.target")

      def ask(user, query):
        """Asks the warehouse as a user of the machine would."""
        return f'sudo -u {user} psql ${database} --tuples-only --no-align --command "{query}"'

      def load(values):
        server.succeed(f"cp --no-preserve=mode {values} ${archive-dir}/sensor/2026/${day}.jsonl")
        server.succeed("systemctl start warehouse-metrics.service")

      def hours():
        return server.succeed(
          ask("reader", "select extract(hour from time at time zone 'UTC'), count, mean, min, max from metrics.hourly where name = 'temperature' order by time")
        ).split()

      with subtest("keeps the database where it was told to"):
        server.succeed("test -f ${data-dir}/PG_VERSION")

      with subtest("loads a day as the hours of its series"):
        load("${file "20,null,22,30"}")
        assert hours() == ["0|2|21|20|22", "1|1|30|30|30"], hours()

      with subtest("keeps the labels that tell series apart"):
        labels = server.succeed(ask("reader", "select labels ->> 'instance' from metrics.hourly where name = 'up'"))
        assert labels.strip() == 'a "quoted" name, with a comma', labels

      with subtest("leaves a file it has loaded alone"):
        server.succeed("systemctl start warehouse-metrics.service")
        server.succeed("journalctl --unit warehouse-metrics.service --lines 5 | grep '0 files loaded'")

      with subtest("replaces a day whose file was written again"):
        load("${file "10,10,10,10"}")
        assert hours() == ["0|3|10|10|10", "1|1|10|10|10"], hours()

      with subtest("says when it last loaded"):
        server.succeed("grep '^warehouse_metrics_loaded_timestamp_seconds [0-9]*$' ${host-metrics.vars.textfiles}/warehouse-metrics.prom")

      with subtest("lets a reader read, and nothing more"):
        server.fail(ask("reader", "delete from metrics.hourly"))
        server.fail(ask("reader", "create table metrics.mine ()"))
        server.fail(ask("reader", "create temporary table mine ()"))

      with subtest("lets nobody else in"):
        server.fail(ask("stranger", "select 1"))
        server.fail("sudo -u reader psql postgres --command 'select 1'")

      with subtest("listens on its socket only"):
        server.fail("ss --tcp --listening --numeric | grep 5432")

      with subtest("loads everything again once emptied"):
        server.succeed("sudo -u ${warehouse.vars.user} psql ${database} --command 'drop schema metrics cascade'")
        server.succeed("systemctl start warehouse-metrics.service")
        assert hours() == ["0|3|10|10|10", "1|1|10|10|10"], hours()
    '';
}
