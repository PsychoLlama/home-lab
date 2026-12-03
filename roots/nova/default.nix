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
    client
    devices
    hosts
    terraform
    ;

  inherit (platform.network.lib) v4;
  inherit (root.lib) network;
in

{
  /**
    A network named by its gateway's address. The host numbers below
    `static` are kept by whoever claims one, and DHCP hands out the rest,
    up to `last`.

    `subnet-id` is the network's /64 of the IPv6 prefix the ISP delegates.
    A stingy ISP delegates few, and the lowest numbers are served first:
    they are in order of how much it hurts to go without.

    # Type

    ```
    network :: { cidr :: String, static :: Int, last :: Int, subnet-id :: Int } -> { cidr :: String, static :: Int, pools :: [Pool], ipv6 :: { subnet-id :: Int } }
    ```
  */
  lib.network =
    {
      cidr,
      static,
      last,
      subnet-id,
    }:
    {
      inherit cidr static;

      pools = [
        {
          start = v4.host cidr static;
          end = v4.host cidr last;
        }
      ];

      ipv6 = { inherit subnet-id; };
    };

  # The domain machines on the tailnet are named under. Not the server's
  # name, nor above it: Headscale refuses both.
  vars.tailnet = "tailnet.nova.selfhosted.city";

  unit =
    datacenter.instance
      {
        name = "nova";
        domain = "selfhosted.city";
        tailnet = root.vars.tailnet;
        timezone = "America/New_York";

        networks = {
          home = network {
            cidr = "10.0.1.1/24";
            static = 100;
            last = 250;
            subnet-id = 0;
          };

          datacenter = network {
            cidr = "10.0.0.1/24";
            static = 100;
            last = 250;
            subnet-id = 1;
          };

          work = network {
            cidr = "10.0.3.1/24";
            static = 100;
            last = 250;
            subnet-id = 2;
          };

          iot = network {
            cidr = "10.0.2.1/24";
            static = 100;
            last = 250;
            subnet-id = 3;
          };

          guest = network {
            cidr = "10.0.4.1/24";
            static = 100;
            last = 250;
            subnet-id = 4;
          };
        };
      }
      [
        terraform.unit
        client.unit

        # Machines on one system share its package set.
        (nixpkgs.instance
          {
            source = inputs.nixpkgs;
            host-platform = "aarch64-linux";
          }
          [
            hosts.nas-001.unit
            hosts.rpi4-001.unit
            hosts.rpi4-002.unit
            hosts.rpi4-003.unit
          ]
        )

        devices.unit
      ];
}
