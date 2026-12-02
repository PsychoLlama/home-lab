# Nova, the lab's only datacenter.
{
  inputs,
  nixpkgs,
  platform,
  root,
  ...
}:

let
  inherit (platform) datacenter;
  inherit (root)
    dashboards
    devices
    hosts
    terraform
    ;

  inherit (platform.network.lib) v4;
  inherit (root.lib) network;
in

{
  /**
    A network named by its gateway's address, handing out the hosts from
    `first` to `last`.

    `subnet-id` is the network's /64 of the IPv6 prefix the ISP delegates.
    A stingy ISP delegates few, and the lowest numbers are served first:
    they are in order of how much it hurts to go without.

    # Type

    ```
    network :: { cidr :: String, first :: Int, last :: Int, subnet-id :: Int } -> { cidr :: String, pools :: [Pool], ipv6 :: { subnet-id :: Int } }
    ```
  */
  lib.network =
    {
      cidr,
      first,
      last,
      subnet-id,
    }:
    {
      inherit cidr;

      pools = [
        {
          start = v4.host cidr first;
          end = v4.host cidr last;
        }
      ];

      ipv6 = { inherit subnet-id; };
    };

  unit =
    datacenter.instance
      {
        name = "nova";
        domain = "selfhosted.city";
        tailnet = "taila3423a.ts.net";
        timezone = "America/New_York";

        networks = {
          home = network {
            cidr = "10.0.1.1/24";
            first = 10;
            last = 250;
            subnet-id = 0;
          };

          datacenter = network {
            cidr = "10.0.0.1/24";
            first = 10;
            last = 200;
            subnet-id = 1;
          };

          work = network {
            cidr = "10.0.3.1/24";
            first = 10;
            last = 250;
            subnet-id = 2;
          };

          iot = network {
            cidr = "10.0.2.1/24";
            first = 10;
            last = 250;
            subnet-id = 3;
          };

          guest = network {
            cidr = "10.0.4.1/24";
            first = 10;
            last = 250;
            subnet-id = 4;
          };
        };
      }
      [
        terraform.unit
        dashboards.unit

        # Machines on one system share its package set.
        (nixpkgs.instance
          {
            source = inputs.nixpkgs;
            system = "aarch64-linux";
          }
          [
            hosts.nas-001.unit
            hosts.rpi4-001.unit
            hosts.rpi4-002.unit
            hosts.rpi4-003.unit
          ]
        )

        devices.access-point.unit
        devices.xbox.unit
        devices.withings.unit

        (devices.sensor.unit {
          name = "esp-001";
          room = "Bedroom";
        })

        (devices.sensor.unit {
          name = "esp-002";
          room = "Living Room";
        })
      ];
}
