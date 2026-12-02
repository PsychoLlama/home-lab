# Service discovery: an etcd server holding DNS records, written by
# whoever learns about a host and served by the DNS server.
{
  lib,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  discovery = self;
  inherit (root)
    dashboards
    datacenter
    host
    metrics
    nixos
    test
    ;
  inherit (dashboards.lib) stat timeseries;
  inherit (discovery.vars) port path;
in

{
  vars = {
    # Where etcd listens for clients. It serves its metrics there too.
    port = 2379;

    # The etcd key all DNS records live under.
    path = "dns";
  };

  # A DNS name for something that can't announce its own.
  host-record = define.collection {
    scope = datacenter.scope;

    type = {
      name = t.str;
      address = t.str;
    };
  };

  # Where host records are kept, for whoever writes them or serves them.
  # Null when the datacenter has no discovery server.
  registry = define.fact {
    scope = datacenter.scope;
    default = null;

    type = t.optional {
      # The DNS zone hosts appear under: `host.nova.example.com`.
      zone = t.str;

      # The etcd path all DNS records live under: `/dns`.
      path = t.str;

      # The etcd key prefix for this zone: `/dns/com/example/nova/host`.
      prefix = t.str;
    };
  };

  unit = define.component (input: {
    type = {
      # Say that etcd's metrics can be scraped, with a `metrics.scrape`.
      # It serves them either way.
      metrics = t.default t.bool false;
    };

    uses = {
      inherit (datacenter) host-domain;
      inherit (host) name address;
      records = discovery.host-record;
    };

    provides =
      {
        host-domain,
        name,
        address,
        records,
      }:
      let
        # "host.nova.example.com" under "dns" is "/dns/com/example/nova/host".
        prefix =
          "/" + lib.concatStringsSep "/" (lib.reverseList (lib.splitString "." "${host-domain}.${path}"));

        # This machine first, then whatever asked for a name.
        static = [ { inherit name address; } ] ++ records;
      in
      [
        (test.vm ./vm.test.nix)

        (discovery.registry {
          zone = host-domain;
          path = "/${path}";
          inherit prefix;
        })

        (lib.optionals input.metrics [
          (metrics.scrape {
            job = "etcd";
            host = name;
            inherit port;
          })

          (dashboards.board {
            name = "etcd";
            title = "etcd";

            rows = [
              {
                panels = [
                  (stat {
                    title = "Cluster Version";
                    expr = "etcd_cluster_version";
                    label = "{{cluster_version}}";
                  })
                  (stat {
                    title = "Total Keys";
                    expr = "etcd_debugging_mvcc_keys_total";
                    decimals = 0;
                    trend = true;
                  })
                  (stat {
                    title = "Current Revision";
                    expr = "etcd_debugging_mvcc_current_revision";
                    decimals = 0;
                    trend = true;
                  })

                  (stat {
                    title = "DB Size";
                    expr = "etcd_debugging_mvcc_total_put_size_in_bytes";
                    unit = "bytes";
                    trend = true;

                    # 100 MiB, then 512.
                    thresholds = [
                      {
                        above = 104857600;
                        color = "yellow";
                      }
                      {
                        above = 536870912;
                        color = "red";
                      }
                    ];
                  })
                ];
              }

              {
                panels = [
                  (timeseries {
                    title = "Store Operations";
                    unit = "ops";

                    series = [
                      {
                        expr = "rate(etcd_debugging_store_reads_total[5m])";
                        legend = "Reads {{action}}";
                      }
                      {
                        expr = "rate(etcd_debugging_store_writes_total[5m])";
                        legend = "Writes {{action}}";
                      }
                    ];
                  })

                  (timeseries {
                    title = "Disk Commit Duration";
                    unit = "s";

                    series = [
                      {
                        expr = "histogram_quantile(0.99, rate(etcd_disk_backend_commit_duration_seconds_bucket[5m]))";
                        legend = "p99";
                      }
                    ];
                  })
                ];
              }

              {
                panels = [
                  (timeseries {
                    title = "Watchers";

                    series = [
                      {
                        expr = "etcd_debugging_mvcc_watcher_total";
                        legend = "Total";
                      }
                      {
                        expr = "etcd_debugging_mvcc_slow_watcher_total";
                        legend = "Slow";
                      }
                    ];
                  })

                  (timeseries {
                    title = "Leases";
                    unit = "ops";

                    series = [
                      {
                        expr = "rate(etcd_debugging_lease_granted_total[5m])";
                        legend = "Granted";
                      }
                      {
                        expr = "rate(etcd_debugging_lease_renewed_total[5m])";
                        legend = "Renewed";
                      }
                      {
                        expr = "rate(etcd_debugging_lease_revoked_total[5m])";
                        legend = "Revoked";
                      }
                    ];
                  })
                ];
              }
            ];
          })
        ])

        # TODO: Add a client service daemon that performs healthchecks and
        # updates etcd.
        (nixos.module (
          { config, pkgs, ... }:

          let
            json = pkgs.formats.json { };
          in

          {
            services.etcd = {
              enable = true;
              package = pkgs.etcd;
              extraConf = {
                # Every address, for whoever scrapes its metrics. etcd asks
                # nobody who they are, so the firewall stays shut: only what
                # the machine already trusts gets in.
                LISTEN_CLIENT_URLS = "http://0.0.0.0:${toString port}";
              };
            };

            # Add static records as soon as the service is ready. Old ones are
            # not removed. They must be purged manually.
            systemd.services.etcd.postStart = lib.concatMapStringsSep "\n" (
              record:
              let
                file = json.generate "${if record.name == name then "host" else record.name}-record.json" {
                  host = record.address;
                  type = "A";
                };
              in
              ''
                ${config.services.etcd.package}/bin/etcdctl put -- ${prefix}/${record.name} < ${file}
              ''
            ) static;
          }
        ))
      ];
  });
}
