# The controller for the access point, with everything it knows kept on a
# volume the host provides.
#
# The access point finds it by address: the controller tells it where to
# report, from "Inform Host" in its settings. Moving this to another
# machine means changing that first.
{
  host,
  platform,
  types,
  self,
  define,
  ...
}:

let
  t = types;
  stacks.wifi = self;
  inherit (platform) datacenter ingress;
  inherit (host) nixos;
  inherit (platform.services) volumes wifi;

  # The mount of the encrypted volume. The controller and its database
  # run only while it is mounted.
  volume.data-dir = t.str;
in

{
  main = define.component (input: {
    type = volume;

    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
    };

    provides =
      { zone, name }:
      [
        (ingress.private {
          name = "unifi.${zone.domain}";
          backend = {
            host = name;
            inherit (wifi.vars) port;
          };
          tls-verify = false;

          # UniFi checks Origin/Referer against its local address.
          strip-origin = true;
        })

        (nixos.module (volumes.lib.bind input.data-dir wifi.vars.systemd))
      ];
  });

  unit = define.group (input: {
    type = volume;

    includes = [
      # MongoDB's passwords: its own, and the controller's.
      (wifi.unit {
        inherit (input) data-dir;
        database = ./database.age;
      })

      # The password of the account UnPoller reads the controller with.
      # Generate with: `openssl rand -hex 24`
      (wifi.metrics { password = ./poller.age; })

      (stacks.wifi.main { inherit (input) data-dir; })
    ];
  });
}
