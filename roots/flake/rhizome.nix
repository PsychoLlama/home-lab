# The flake's `rhizome` output: the roots this lab is written in, and
# each evaluation made of them.
#
# An evaluation is a value. Whatever is in one may read what came of it,
# or of another, so long as only a value depends on it and never what is
# stated.
{
  rhizome,
  flake,
  platform,
  nova,
  dashboards,
  root,
  self,
  define,
  ...
}:

let
  inherit (self.vars) evaluations;
  inherit (nova.devices) sensors;
  inherit (nova.stacks.observability) grafana;
in

{
  vars.evaluations = {
    # The datacenter and every output.
    flake = rhizome.eval { name = "home-lab"; } [ root.unit ];

    # The dashboards, told what they need of the lab. Nothing reads this
    # but Terraform's file, so a deploy never evaluates it.
    dashboards = rhizome.eval { name = "home-lab/dashboards"; } [
      (grafana (evaluations.flake.collect grafana))
      (sensors.location.each (evaluations.flake.collect sensors.location))

      dashboards.unit
    ];
  };

  unit = define.component {
    provides = [
      (flake.export.rhizome.roots {
        inherit platform nova dashboards;
        flake = root;
      })

      (flake.export.rhizome.evaluations evaluations)
    ];
  };
}
