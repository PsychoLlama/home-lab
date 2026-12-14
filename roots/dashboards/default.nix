# Dashboards: what the lab looks like from the outside. A file each, laid
# out as Grafana's folders are: `services/dns.nix` is filed under
# Services, and `home.nix` under nothing.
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
    hosts
    main
    services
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

      # The folder it is filed under, by title: `Services`. Without one
      # it is filed under nothing.
      folder = t.optional t.str;

      # What it is, a word each: `[ "nova" "service" ]`. Boards are
      # listed by these, on `main`.
      tags = t.default (t.list t.str) [ ];

      # How far back it looks when opened, and how often it looks again.
      period = t.default t.str "6h";
      refresh = t.default t.str "30s";

      # Choices at the top of the board, each a dropdown of every value
      # `label` has on `metric`. Queries say `$name` for what is chosen.
      # `metric` may narrow itself by an earlier choice, with matchers.
      variables = t.default (t.list {
        name = t.str;
        title = t.str;
        metric = t.str;
        label = t.str;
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
      main.unit

      hosts.host.unit
      hosts.overview.unit
      hosts.unit.unit

      services.dhcp.unit
      services.dns.unit
      services.home-automation.unit
      services.monitoring.unit
      services.network.unit
      services.notifications.unit
      services.proxy.unit
      services.relay.unit
      services.storage.unit
      services.sync.unit
      services.vpn.unit
    ];
  };
}
