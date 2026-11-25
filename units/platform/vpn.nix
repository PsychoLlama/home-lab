# The tailnet. Access between machines is granted by tag, and Terraform
# applies the tags, so a machine only has to say which ones it carries.
{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) level;
in

{
  # A tag this machine carries, written by whatever runs on it.
  tag = rhizome.channel "vpn.tag" {
    level = level.host;
    type.input = t.str;
    merge = rhizome.merge.list;
  };

  # A machine on the tailnet, with every tag it carries.
  node = rhizome.channel "vpn.node" {
    level = level.fleet;
    type.input = {
      name = t.str;
      tags = t.list t.str;
    };
    merge = rhizome.merge.list;
    optional = true;
  };
}
