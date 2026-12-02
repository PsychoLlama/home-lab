# DHCP: how full each network's pool is, and what Kea is being asked.
{ platform, define, ... }:

let
  inherit (platform) dashboards;
  inherit (dashboards.lib)
    gauge
    stat
    table
    timeseries
    ;
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "kea-dhcp";
        title = "Kea DHCP";
        folder = "Lab/Services";

        rows = [
          {
            panels = [
              (stat {
                title = "Addresses Assigned";
                expr = "sum(kea_dhcp4_addresses_assigned_total)";
                decimals = 0;
              })
              (stat {
                title = "Total Pool Size";
                expr = "sum(kea_dhcp4_addresses_total)";
                decimals = 0;
              })

              (gauge {
                title = "Pool Utilization";
                expr = "sum(kea_dhcp4_addresses_assigned_total) / sum(kea_dhcp4_addresses_total) * 100";
                unit = "percent";
                min = 0;
                max = 100;

                thresholds = [
                  {
                    above = 70;
                    color = "yellow";
                  }
                  {
                    above = 90;
                    color = "red";
                  }
                ];
              })

              (stat {
                title = "Declined Addresses";
                expr = "sum(kea_dhcp4_addresses_declined_total)";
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
              (table {
                title = "Pool Utilization by Subnet";

                labels = [
                  {
                    name = "subnet";
                    title = "Subnet";
                  }
                  {
                    name = "pool";
                    title = "Pool";
                  }
                ];

                values = [
                  {
                    expr = ''sum by (subnet, pool) (kea_dhcp4_addresses_assigned_total{pool!=""})'';
                    title = "Assigned";
                  }
                  {
                    expr = ''sum by (subnet, pool) (kea_dhcp4_addresses_total{pool!=""})'';
                    title = "Total";
                  }
                ];
              })
            ];
          }

          {
            panels = [
              (timeseries {
                title = "DHCP Packets";
                unit = "pps";

                series = [
                  {
                    expr = "rate(kea_dhcp4_packets_received_total[5m])";
                    legend = "Recv {{operation}}";
                  }
                  {
                    expr = "rate(kea_dhcp4_packets_sent_total[5m])";
                    legend = "Sent {{operation}}";
                  }
                ];
              })

              (timeseries {
                title = "Lease Activity";
                unit = "ops";

                series = [
                  {
                    expr = "sum by (subnet) (rate(kea_dhcp4_leases_reused_total[5m]))";
                    legend = "Reused {{subnet}}";
                  }
                  {
                    expr = "sum by (subnet) (rate(kea_dhcp4_addresses_reclaimed_total[5m]))";
                    legend = "Reclaimed {{subnet}}";
                  }
                ];
              })
            ];
          }
        ];
      })
    ];
  };
}
