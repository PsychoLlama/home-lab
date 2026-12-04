{
  lib,
  pkgs,
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services) ingest logs traces;
  inherit (traces.vars) port user;

  sent = "http://server:${toString ingest.vars.ports.ingest}";
  asked = "localhost:${toString port}${traces.vars.query}/api";

  data-dir = "/srv/traces";

  # One span, as OpenTelemetry sends it: ended at `$now`, a second long.
  span = pkgs.writeText "span.json" (
    lib.strings.toJSON {
      resourceSpans = [
        {
          resource.attributes = [
            {
              key = "service.name";
              value.stringValue = "greeter";
            }
          ];

          scopeSpans = [
            {
              spans = [
                {
                  traceId = "5b8efff798038103d269b633813fc60c";
                  spanId = "eee19b7ec3c1b174";
                  name = "say-hello";
                  kind = 1;
                  startTimeUnixNano = "$start";
                  endTimeUnixNano = "$end";
                }
              ];
            }
          ];
        }
      ];
    }
  );
in

{
  tree = test.datacenter { } [
    (test.host { name = "server"; } [
      (traces.store { inherit data-dir; })
      ingest.unit

      # Nothing here collects metrics or logs.
      (rhizome.discard metrics.scrape)
      (rhizome.discard logs.parse)
      (rhizome.discard ingest.server)

      (nixos.module {
        networking.firewall.allowedTCPPorts = [ ingest.vars.ports.ingest ];
        systemd.tmpfiles.rules = [ "d ${data-dir} 0700 ${user} ${user}" ];
      })
    ])

    (test.host { name = "client"; } [
      (nixos.module {
        environment.systemPackages = [ pkgs.envsubst ];
      })
    ])
  ];

  script =
    # python
    ''
      start_all()
      server.wait_for_unit("victoriatraces.service")
      server.wait_for_unit("vmauth.service")
      client.wait_for_unit("multi-user.target")

      with subtest("a span sent to the ingest is kept"):
        client.succeed(
          "end=$(date +%s%N) start=$((end - 1000000000)) envsubst < ${span}"
          " | curl --fail --silent ${sent}${traces.vars.otlp}"
          " --header 'Content-Type: application/json' --data-binary @-"
        )

        server.wait_until_succeeds(
          "curl --fail --silent ${asked}/services | grep --count greeter",
          timeout=120,
        )

      with subtest("and found by its trace, as Jaeger would be asked"):
        server.wait_until_succeeds(
          "curl --fail --silent ${asked}/traces/5b8efff798038103d269b633813fc60c | grep --count say-hello",
          timeout=120,
        )

      with subtest("whoever can send can't read"):
        client.fail("curl --fail --silent ${sent}${traces.vars.query}/api/services")

      with subtest("keeps the traces where it was told to"):
        server.succeed("test -d ${data-dir}/partitions")
    '';
}
