# What each systemd unit takes of its machine: the processor, memory and
# disk the kernel accounts to its control group, and how long it was left
# waiting for them. The collector reads them itself, so nothing else runs.
#
# A control group is named by where it is among the others, as `id`:
# `/system.slice/coredns.service`. A slice is counted too, as the sum of
# what is in it.
{
  lib,
  host,
  root,
  self,
  define,
  ...
}:

let
  unit-metrics = self;
  inherit (root.services) collector ingest;
  inherit (unit-metrics.vars) job;
in

{
  # The scrape job its series arrive under.
  vars.job = "units";

  unit = define.component {
    uses = {
      inherit (host) name;
      inherit (ingest) server;
    };

    provides =
      { name, server }:
      let
        # Alloy writes strings as JSON does.
        string = builtins.toJSON;
      in
      [
        (collector.pipeline.each (
          lib.optional (server != null) {
            name = "units";

            config = ''
              prometheus.exporter.cadvisor "units" {
                // There are no containers to ask about, only control groups.
                store_container_labels = false

                enabled_metrics = ["cpu", "memory", "diskIO", "pressure", "oom_event"]

                // It would look every second, for a scrape that doesn't.
                housekeeping_interval = ${string collector.vars.interval}
              }

              // Named as every other target of this machine is.
              discovery.relabel "units" {
                targets = prometheus.exporter.cadvisor.units.targets

                rule {
                  target_label = "instance"
                  replacement  = ${string name}
                }

                rule {
                  target_label = "job"
                  replacement  = ${string job}
                }
              }

              prometheus.scrape "units" {
                targets         = discovery.relabel.units.output
                scrape_interval = ${string collector.vars.interval}
                scrape_timeout  = ${string collector.vars.timeout}

                // Each sample says when it was read, which is not when it
                // was scraped: some arrive twice, and then none for two
                // scrapes. A graph of them is dots.
                honor_timestamps = false
                forward_to      = [prometheus.remote_write.ingest.receiver]
              }
            '';
          }
        ))
      ];
  };
}
