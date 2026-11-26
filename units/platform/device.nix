# Things on the network that aren't ours to configure: consoles, sensors,
# the access point. A device says what it needs from the lab, and whichever
# machine provides that picks it up.
{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) datacenter;
in

rhizome.unit "device" {
  # A fixed address, for the DHCP server.
  reservation = rhizome.channel {
    level = datacenter.level;
    merge = rhizome.merge.list;
    optional = true;

    type = {
      name = t.str;
      mac = t.str;
      address = t.str;

      # Give it a DNS name. For devices that don't send a hostname of their
      # own for service discovery to record.
      publish = t.default t.bool false;
    };
  };

  # Ports opened to the internet and sent to one address.
  forward = rhizome.channel {
    level = datacenter.level;
    merge = rhizome.merge.list;
    optional = true;

    type = {
      address = t.str;
      tcp = t.default (t.list t.int) [ ];
      udp = t.default (t.list t.int) [ ];
    };
  };
}
