{
  types,
  units,
  define,
  ...
}:

let
  t = types;
  inherit (units) datacenter host;
in

{
  # Somewhere metrics can be scraped. Prometheus reads these to know where
  # to look, and whoever decides access reads them to let it through.
  scrape = define.collection {
    scope = datacenter.scope;

    type = {
      # The scrape job this belongs to.
      job = t.str;
      host = host.name.type;
      port = t.int;

      # The path metrics are served at.
      path = t.default t.str "/metrics";

      # Where to reach it, when that isn't its name.
      address = t.default (t.either t.str t.null) null;
    };

  };
}
