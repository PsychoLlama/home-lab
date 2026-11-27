# VM tests, and stand-ins for the datacenter and host scopes to write them
# with. A test describes its machines as a tree, the same way the lab is
# described.
{
  lib,
  rhizome,
  units,
  inputs,
  self,
  module,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) datacenter host nixos;
in

{
  # A node of the test, by name. Reaches the root.
  node = module.channel "node" {
    merge = rhizome.merge.list;

    type = {
      name = host.name.type;
      module = t.any;
    };
  };

  # A datacenter holding only its name and networks.
  datacenter = datacenter.level.scope module "datacenter" (cfg: {
    input = {
      name = t.default t.str "test";
      domain = t.default t.str "example.com";
      networks = t.default t.attrs { };
    };

    config = [
      (datacenter.networks (lib.mapAttrs datacenter.lib.network cfg.networks))

      (datacenter.zone {
        inherit (cfg) domain;
        datacenter = cfg.name;
        tailnet = "example.ts.net";
      })
    ];
  });

  # A machine holding only what the test gives it: no baseline.
  host = host.level.scope module "host" (cfg: {
    input = {
      name = host.name.type;

      # Needed only by units that tell others where the machine is.
      address = t.default host.address.type "192.0.2.1";
    };

    label = cfg.name;

    config = [
      (host.name cfg.name)
      (host.address cfg.address)
      self.collect
    ];
  });

  collect = module.component "collect" {
    uses = {
      inherit (host) name;
      entries = nixos.module;
    };

    config =
      { name, entries }:
      [
        (self.node {
          inherit name;
          module.imports = map nixos.lib.locate entries;
        })
      ];
  };

  /**
    The `nodes` of a NixOS test, from a tree of test hosts.

    # Type

    ```
    nodes :: Node | [Node] -> { [String] :: Module }
    ```
  */
  lib.nodes =
    tree:
    lib.listToAttrs (
      map (node: lib.nameValuePair node.name node.module) ((rhizome.eval { } tree).collect self.node)
    );

  # A VM test, as a NixOS test module. Reaches the root.
  check = module.channel "check" {
    merge = rhizome.merge.list;

    type = {
      name = t.str;
      module = t.any;
    };
  };

  /**
    A VM test: its machines as a tree, and a script to drive them. Include
    it in `units.tests.unit` to make it a flake check of the same name.

    # Type

    ```
    vm :: String -> { tree :: Node | [Node], script :: String } -> Emission
    ```
  */
  lib.vm =
    name:
    { tree, script }:
    self.check {
      inherit name;

      module = {
        inherit name;
        nodes = self.lib.nodes tree;
        testScript = script;

        # What every machine in the lab has, that modules may rely on.
        defaults.imports = [
          inputs.colmena.nixosModules.deploymentOptions
          inputs.colmena.nixosModules.assertionModule
          inputs.agenix.nixosModules.default
        ];
      };
    };
}
