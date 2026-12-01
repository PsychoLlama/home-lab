# The Xbox. It gets a fixed address so Xbox Live's ports can be forwarded
# to it.
{
  platform,
  self,
  define,
  ...
}:

let
  xbox = self;
  inherit (platform.services) dhcp gateway;
  inherit (xbox.vars) adapters active;
in

{
  vars = {
    # It has two network adapters, and each is a different device as far as
    # the network can tell. Both keep their address.
    adapters = {
      # Plugged into the datacenter network.
      wired = {
        address = "10.0.0.250";
        mac = "C4:CB:76:F1:58:EF";
      };

      # On the IoT network.
      wireless = {
        address = "10.0.2.250";
        mac = "C4:CB:76:F1:58:EC";
      };
    };

    # The one in use. Ports can only be forwarded to one.
    active = adapters.wired;
  };
  unit = define.component {
    provides = [
      (dhcp.reservation adapters.wired)
      (dhcp.reservation adapters.wireless)

      # Multiplayer on Xbox Live.
      (gateway.port-forward {
        inherit (active) address mac;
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
}
