{
  rhizome,
  host,
  root,
  ...
}:

let
  inherit (root) metrics test;
  inherit (host) nixos;
  inherit (root.services) drives;

  served = "curl --fail --silent localhost:${toString drives.vars.port}/metrics";
in

{
  tree = test.datacenter { } [
    (test.host { name = "machine"; } [
      drives.unit

      # Nothing here scrapes or alerts.
      (rhizome.discard metrics.scrape)
      (rhizome.discard metrics.alert)

      # An NVMe drive that keeps nothing, beside the disk it boots from:
      # that one can't say how it is.
      (nixos.module {
        virtualisation.qemu.options = [
          "-blockdev driver=null-co,node-name=spare,size=1073741824,read-zeroes=on"
          "-device nvme,serial=spare,drive=spare"
        ];
      })
    ])
  ];

  script =
    # python
    ''
      machine.wait_for_unit("prometheus-smartctl-exporter.service")
      machine.wait_for_open_port(${toString drives.vars.port})

      with subtest("finds the drive on its own, and reads its health"):
        machine.wait_until_succeeds("${served} | grep 'smartctl_device_smart_status{device=\"nvme0\"} 1'")

      with subtest("reports what the alerts are written against"):
        for metric in ["critical_warning", "percentage_used", "media_errors"]:
          machine.succeed(f"${served} | grep '^smartctl_device_{metric}{{device=\"nvme0\"}}'")
    '';
}
