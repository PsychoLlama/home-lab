# DNS: what CoreDNS is asked, how fast it answers, and whether the
# resolvers it forwards to are keeping up.
{ root, define, ... }:

let
  dashboards = root;
  inherit (dashboards.lib) logs stat timeseries;

  # A latency for each of the usual quantiles, from a histogram's buckets
  # summed `by` the labels given.
  quantiles =
    by: buckets:
    map
      (quantile: {
        expr = "histogram_quantile(${quantile.at}, sum by (${by}) (rate(${buckets}[5m])))";
        legend = quantile.name;
      })
      [
        {
          at = "0.5";
          name = "p50";
        }
        {
          at = "0.9";
          name = "p90";
        }
        {
          at = "0.99";
          name = "p99";
        }
      ];
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "dns";
        title = "DNS";
        folder = "Nova/Services";

        tags = [
          "nova"
          "service"
        ];

        rows = [
          {
            panels = [
              (stat {
                title = "Version";
                expr = "coredns_build_info";
                label = "{{version}}";
              })

              (stat {
                title = "Requests";
                expr = "sum(rate(coredns_dns_requests_total[5m]))";
                unit = "reqps";
                decimals = 1;
                trend = true;
              })

              (stat {
                title = "Answered from Cache";
                expr = "sum(rate(coredns_cache_hits_total[5m])) / sum(rate(coredns_cache_requests_total[5m])) * 100";
                unit = "percent";
                decimals = 0;
                trend = true;
              })

              (stat {
                title = "Cached Names";
                expr = "sum(coredns_cache_entries)";
                decimals = 0;
              })

              (stat {
                title = "Server Failures (24h)";
                expr = ''sum(increase(coredns_dns_responses_total{rcode="SERVFAIL"}[24h])) or vector(0)'';
                decimals = 0;
                thresholds = [
                  {
                    above = 1;
                    color = "yellow";
                  }
                ];
              })

              (stat {
                title = "Panics (24h)";
                expr = "sum(increase(coredns_panics_total[24h]))";
                decimals = 0;
                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Requests by Type";
                unit = "reqps";

                series = [
                  {
                    expr = "sum by (type) (rate(coredns_dns_requests_total[5m]))";
                    legend = "{{type}}";
                  }
                ];
              })

              (timeseries {
                title = "Responses by Code";
                unit = "reqps";

                series = [
                  {
                    expr = "sum by (rcode) (rate(coredns_dns_responses_total[5m]))";
                    legend = "{{rcode}}";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "Time to Answer";
                unit = "s";
                series = quantiles "le" "coredns_dns_request_duration_seconds_bucket";
              })

              (timeseries {
                title = "Cache";
                unit = "reqps";

                series = [
                  {
                    expr = "sum(rate(coredns_cache_hits_total[5m]))";
                    legend = "Hits";
                    color = "green";
                  }
                  {
                    expr = "sum(rate(coredns_cache_misses_total[5m]))";
                    legend = "Misses";
                    color = "orange";
                  }
                ];
              })
            ];
          }

          {
            title = "Upstream";

            panels = [
              (timeseries {
                title = "Forwarded Requests";
                unit = "reqps";

                series = [
                  {
                    expr = "sum by (to) (rate(coredns_proxy_request_duration_seconds_count[5m]))";
                    legend = "{{to}}";
                  }
                ];
              })

              (timeseries {
                title = "Time to Answer";
                unit = "s";
                series = quantiles "le" "coredns_proxy_request_duration_seconds_bucket";
              })

              (stat {
                title = "Failed Health Checks (24h)";
                width = 4;
                expr = "sum(increase(coredns_forward_healthcheck_broken_total[24h]))";
                decimals = 0;
                thresholds = [
                  {
                    above = 1;
                    color = "red";
                  }
                ];
              })
            ];
          }

          {
            title = "Queries";

            panels = [
              (logs.table {
                title = "Names";

                query = ''
                  {_SYSTEMD_UNIT="coredns.service"} dns.name:* | stats by (dns.name) count() queries
                '';

                labels = [
                  {
                    name = "dns.name";
                    title = "Name";
                  }
                ];

                values = [
                  {
                    name = "queries";
                    title = "Queries";
                  }
                ];
              })

              (logs.table {
                title = "Clients";
                width = 6;

                query = ''
                  {_SYSTEMD_UNIT="coredns.service"} dns.client:* | stats by (dns.client) count() queries
                '';

                labels = [
                  {
                    name = "dns.client";
                    title = "Client";
                  }
                ];

                values = [
                  {
                    name = "queries";
                    title = "Queries";
                  }
                ];
              })

              (logs.table {
                title = "Not Answered";

                query = ''
                  {_SYSTEMD_UNIT="coredns.service"} dns.rcode:* dns.rcode:!=NOERROR | stats by (dns.name, dns.rcode) count() queries
                '';

                labels = [
                  {
                    name = "dns.name";
                    title = "Name";
                  }
                  {
                    name = "dns.rcode";
                    title = "Code";
                  }
                ];

                values = [
                  {
                    name = "queries";
                    title = "Queries";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.records {
                title = "Latest";
                query = ''{_SYSTEMD_UNIT="coredns.service"} dns.name:*'';
                limit = 500;

                fields = [
                  {
                    name = "dns.type";
                    title = "Type";
                  }
                  {
                    name = "dns.name";
                    title = "Name";
                  }
                  {
                    name = "dns.client";
                    title = "Client";
                  }
                  {
                    name = "dns.rcode";
                    title = "Code";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (logs.lines {
                title = "Logs";
                query = ''{_SYSTEMD_UNIT="coredns.service"} !dns.name:*'';
              })
            ];
          }
        ];
      })
    ];
  };
}
