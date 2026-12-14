# The network: what crosses the line to the internet, and how near that
# is to what the ISP sells.
{
  nova,
  root,
  define,
  ...
}:

let
  dashboards = root;
  inherit (dashboards.lib)
    gauge
    stat
    timeseries
    ;
  inherit (nova.stacks.router.vars) wan;

  # What the ISP sells, in bits a second. It names 50 Mbps down and no
  # figure up. A speed test measured 55.1 down and 11.2 up, so up is
  # taken to be 10.
  plan = {
    download = 50 * 1000 * 1000;
    upload = 10 * 1000 * 1000;
  };

  # Bytes over the line since the router started, as it counts them: what
  # it receives there is downloaded.
  line = {
    download = ''node_network_receive_bytes_total{device="${wan}"}'';
    upload = ''node_network_transmit_bytes_total{device="${wan}"}'';
  };

  # Bits a second, of a count of bytes.
  speed = counter: "rate(${counter}[5m]) * 8";

  # Bytes over the period the board looks at.
  total = counter: "increase(${counter}[$__range])";

  # A speed against what the plan allows: the dial ends there, and the
  # graph draws a line across.
  dial =
    title: direction:
    gauge {
      inherit title;
      expr = speed line.${direction};
      unit = "bps";
      min = 0;
      max = plan.${direction};
    };

  history =
    title: direction:
    timeseries {
      inherit title;
      unit = "bps";
      min = 0;

      thresholds = [
        {
          above = plan.${direction};
          color = "red";
        }
      ];

      series = [
        {
          expr = speed line.${direction};
          legend = "Speed";
        }
      ];
    };
in

{
  unit = define.component {
    provides = [
      (dashboards.board {
        name = "network";
        title = "Network";
        folder = "Services";

        tags = [
          "nova"
          "service"
        ];

        period = "24h";

        rows = [
          {
            title = "Internet";

            panels = [
              (stat {
                title = "Downloaded";
                expr = total line.download;
                unit = "bytes";
              })

              (stat {
                title = "Uploaded";
                expr = total line.upload;
                unit = "bytes";
              })

              (dial "Download" "download")
              (dial "Upload" "upload")
            ];
          }

          {
            panels = [
              (history "Download" "download")
              (history "Upload" "upload")
            ];
          }
        ];
      })
    ];
  };
}
