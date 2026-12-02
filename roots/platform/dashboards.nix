# Dashboards: what the lab looks like from the outside. They are managed
# apart from the machines, so changing one needs no deploy.
{
  types,
  root,
  define,
  ...
}:

let
  t = types;
  inherit (root) datacenter;
in

{
  # Where dashboards are shown. Whoever runs the server says so, and
  # whoever manages what is on it reads this to find it.
  server = define.fact {
    scope = datacenter.scope;

    type = {
      url = t.str;
    };
  };
}
