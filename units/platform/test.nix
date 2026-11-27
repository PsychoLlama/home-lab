# VM tests, and stand-ins for the datacenter and host scopes to write them
# with. A test describes its machines as a tree, the same way the lab is
# described.
{
  lib,
  rhizome,
  units,
  inputs,
  self,
  define,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) datacenter host nixos;
in

{
  # A node of the test, by name. Reaches the root.
  node = define.fact (
    { many, as, ... }: {
      holds = many as.list;

      type = {
        name = host.name.type;
        module = t.any;
      };
    }
  );

  # A datacenter holding only its name and networks.
  datacenter = datacenter.scope.instance (input: {
    type = {
      name = t.default t.str "test";
      domain = t.default t.str "example.com";
      networks = t.default t.attrs { };
    };

    includes = [
      (datacenter.networks (lib.mapAttrs datacenter.lib.network input.networks))

      (datacenter.zone {
        inherit (input) domain;
        datacenter = input.name;
        tailnet = "example.ts.net";
      })
    ];
  });

  # A machine holding only what the test gives it: no baseline.
  host = host.scope.instance (input: {
    type = {
      name = host.name.type;

      # Needed only by units that tell others where the machine is.
      address = t.default host.address.type "192.0.2.1";
    };

    label = input.name;

    includes = [
      (host.name input.name)
      (host.address input.address)
      self.collect
    ];
  });

  collect = define.unit {
    uses = {
      inherit (host) name;
      entries = nixos.module;
    };

    provides =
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
  check = define.fact (
    { many, as, ... }: {
      holds = many as.list;

      type = {
        name = t.str;
        module = t.any;
      };
    }
  );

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
