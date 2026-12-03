# The Xbox. It keeps an address so Xbox Live's ports can be forwarded to
# it.
{
  platform,
  self,
  define,
  ...
}:

let
  xbox = self;
  inherit (platform) datacenter network;
  inherit (platform.services) gateway;
  inherit (xbox.vars) adapters active;
in

{
  vars = {
    # It has two network adapters, and each is a different device as far as
    # the network can tell. Both keep their address.
    adapters = {
      # Plugged into the datacenter network.
      wired = {
        network = "datacenter";
        host = 50;
        mac = "C4:CB:76:F1:58:EF";
      };

      # On the IoT network.
      wireless = {
        network = "iot";
        host = 50;
        mac = "C4:CB:76:F1:58:EC";
      };
    };

    # The one in use. Ports can only be forwarded to one.
    active = adapters.wired;
  };

  # Multiplayer on Xbox Live.
  forward = define.component {
    uses = { inherit (datacenter) networks; };

    provides =
      { networks }:
      [
        (gateway.port-forward {
          address = network.lib.address networks active;
          inherit (active) mac;
          tcp = [ 3074 ];
          udp = [
            3074
            3075
            88
            500
            3544
            4500
          ];
        })
      ];
  };

  unit = define.group {
    includes = [
      (network.device adapters.wired)
      (network.device adapters.wireless)
      xbox.forward
    ];
  };
}
