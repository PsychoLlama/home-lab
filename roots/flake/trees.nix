# The trees this flake evaluates, published as `rhizome.trees`. A tree is
# a value: whatever is in one may read what came of it, or of another, so
# long as only a value depends on it and never what is stated.
{
  inputs,
  rhizome,
  flake,
  nova,
  dashboards,
  root,
  self,
  define,
  ...
}:

let
  trees = self;
  inherit (trees.vars) lab;
  inherit (nova.devices) sensors;
  inherit (nova.stacks.observability) grafana;
in

{
  vars = {
    # The datacenter and every output.
    lab = rhizome.eval { name = "home-lab"; } [ root.unit ];

    # The dashboards, told what they need of the lab. Nothing reads this
    # but Terraform's file, so a deploy never evaluates it.
    dashboards = rhizome.eval { name = "home-lab/dashboards"; } [
      (grafana (lab.collect grafana))
      (sensors.location.each (lab.collect sensors.location))

      dashboards.unit
    ];
  };

  unit = define.component {
    provides = [ (flake.output { rhizome.trees = trees.vars; }) ];
  };
}
