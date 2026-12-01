{
  types,
  nixpkgs,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  nixos = self;
  inherit (root) host;
  inherit (root.pkgs) stable;
in

{
  # A NixOS module for the machine.
  module = define.collection {
    scope = host.scope;
    type = t.module;
    combine = map nixos.lib.locate;
  };

  # A machine, ready to be built: its name, modules, and the package set
  # to build them with.
  machine = define.collection {
    type = {
      name = host.name.type;
      pkgs = nixpkgs.pkgs.type;
      modules = t.list t.module;
    };
  };

  lib = {
    /**
      A module as its writer emitted it, wrapped so errors name the file
      of the unit that wrote it.

      # Type

      ```
      locate :: { file :: Path, value :: Module } -> Module
      ```
    */
    locate =
      { file, value }:
      {
        _file = file;
        imports = [ value ];
      };
  };

  # Hands the host's modules to whoever builds it.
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
        (nixos.machine {
          inherit name modules;
          pkgs = stable;
        })
      ];
  };
}
