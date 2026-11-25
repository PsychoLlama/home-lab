{ rhizome, units, ... }:

let
  t = rhizome.types;
  inherit (units.platform) level;
in

{
  # Somewhere metrics can be scraped. Prometheus reads these to know where
  # to look, and Terraform reads them to let it through.
  target = rhizome.channel "prometheus.target" {
    level = level.fleet;

    type.input = {
      # The scrape job this belongs to.
      job = t.str;
      host = t.str;
      port = t.int;

      # The tag carried by the machine being scraped.
      tag = t.str;
    };

    merge = rhizome.merge.list;
    optional = true;
  };
}
