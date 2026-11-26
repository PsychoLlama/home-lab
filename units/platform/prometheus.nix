{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) datacenter host;
in

rhizome.unit "prometheus" {
  # Somewhere metrics can be scraped. Prometheus reads these to know where
  # to look, and Terraform reads them to let it through.
  target = rhizome.channel {
    level = datacenter.level;

    type = {
      # The scrape job this belongs to.
      job = t.str;
      host = host.name.type;
      port = t.int;

      # Where to reach it, when that isn't its name.
      address = t.default (t.either t.str t.null) null;

      # The tag carried by the machine being scraped. Null when it isn't on
      # the tailnet, and needs no grant.
      tag = t.default (t.either units.services.vpn.tag.type t.null) null;
    };

    merge = rhizome.merge.list;
    optional = true;
  };
}
