# What a machine is deployed from. Whoever deploys the datacenter reads
# every machine here, and builds each from its modules.
{
  types,
  nixpkgs,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  deploy = self;
  inherit (host) nixos;
  inherit (root.pkgs) stable;
in

{
  # A machine, ready to be built: its name, modules, and the package set
  # to build them with.
  machine = define.collection {
    type = {
      name = host.name.type;
      pkgs = nixpkgs.pkgs.type;
      modules = t.list t.module;
    };
  };

  # Hands the host's modules to whoever deploys it.
  unit = define.component {
    uses = {
      inherit (host) name;
      inherit stable;
      modules = nixos.module;
    };

    provides =
      {
        name,
        stable,
        modules,
      }:
      [
        (deploy.machine {
          inherit name modules;
          pkgs = stable;
        })
      ];
  };
}
