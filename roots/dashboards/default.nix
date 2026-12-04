# Dashboards: what the lab looks like from the outside. A file each, laid
# out as Grafana's folders are: `nova/services/dns.nix` is filed under
# Nova/Services, and `home.nix` under nothing.
#
# They are a tree of their own, evaluated only when Terraform asks. A
# deploy never reads them, and changing one needs no deploy.
{
  lib,
  types,
  root,
  define,
  ...
}:

let
  t = types;
  dashboards = root;

  inherit (dashboards)
    claude
    health
    home
    nova
    terraform
    ;
in

{
  lib = import ./_lib { inherit lib types; };

  # One dashboard.
  board = define.collection {
    type = {
      # What it is called in links: `/d/caddy`.
      name = t.str;

      title = t.str;

      # The folder it is filed under, by title, and the folders that one
      # is inside: `Nova/Services`. Without one it is filed under nothing.
      folder = t.optional t.str;

      # How far back it looks when opened, and how often it looks again.
      period = t.default t.str "6h";
      refresh = t.default t.str "30s";

      # Choices at the top of the board, each a dropdown of every value
      # `label` has on `metric`. Queries say `$name` for what is chosen.
      # `metric` may narrow itself by an earlier choice, with matchers.
      # With `all`, everything is a choice too, and the first: it is a
      # regular expression then, for queries to match with `=~`.
      variables = t.default (t.list {
        name = t.str;
        title = t.str;
        metric = t.str;
        label = t.str;
        all = t.default t.bool false;
      }) [ ];

      rows = t.list {
        # A heading above the row.
        title = t.optional t.str;

        # Made with `lib.stat` and the like.
        panels = t.list t.attrs;
      };
    };
  };

  unit = define.group {
    includes = [
      terraform.unit

      claude.overview.unit
      claude.repository.unit
      claude.session.unit
      health.unit
      home.unit

      nova.hosts.host.unit
      nova.hosts.overview.unit

      nova.services.dhcp.unit
      nova.services.dns.unit
      nova.services.home-automation.unit
      nova.services.monitoring.unit
      nova.services.notifications.unit
      nova.services.proxy.unit
      nova.services.relay.unit
      nova.services.storage.unit
      nova.services.sync.unit
      nova.services.vpn.unit
    ];
  };
}
