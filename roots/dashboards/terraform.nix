# What `terraform/observability` reads: where Grafana is, and each board
# as Grafana stores it.
{
  lib,
  nova,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  terraform = self;
  dashboards = root;

  inherit (nova.stacks.observability) grafana;
in

{
  config = define.fact {
    type = t.attrs;
  };

  unit = define.component {
    uses = {
      inherit (dashboards) board;
      inherit grafana;
    };

    provides =
      { board, grafana }:
      [
        (terraform.config {
          inherit (grafana) url;

          # By the name in its link.
          boards = lib.listToAttrs (
            map (
              board:
              lib.nameValuePair board.name {
                inherit (board) folder;
                json = dashboards.lib.render grafana.datasources board;
              }
            ) board
          );
        })
      ];
  };
}
