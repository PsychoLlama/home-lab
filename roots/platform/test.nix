# VM tests, and stand-ins for the datacenter and host scopes to write them
# with. A unit states its test beside what else it provides, and the test
# describes its machines as a tree, the same way the lab is described.
{
  lib,
  rhizome,
  root,
  inputs,
  self,
  define,
  ...
}:

let
  t = rhizome.types;
  test = self;
  inherit (root) datacenter host nixos;
in

{
  # A node of the test, by name. Reaches the root.
  node = define.collection {
    type = {
      name = host.name.type;
      module = t.module;
    };
  };

  # A datacenter holding only its name and networks.
  datacenter = datacenter.scope.instance (input: {
    type = {
      name = t.default t.str "test";
      domain = t.default t.str "example.com";
      networks = t.default t.attrs { };
    };

    includes = [
      (datacenter.networks (datacenter.lib.networks input.networks))

      (datacenter.zone {
        inherit (input) domain;
        datacenter = input.name;
        tailnet = "example.ts.net";
      })

      # A test reads only what it is about.
      (rhizome.discard datacenter.networks)
      (rhizome.discard datacenter.zone)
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
      test.collect
    ];
  });

  collect = define.unit {
    uses = {
      inherit (host) name;
      modules = nixos.module;
    };

    provides =
      { name, modules }:
      [
        (test.node {
          inherit name;
          module.imports = modules;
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
      map (node: lib.nameValuePair node.name node.module) (
        (rhizome.eval { name = "test"; } tree).collect test.node
      )
    );

  # A VM test of the unit that states it: the path of a `vm.test.nix`
  # beside it. Reaches the root, so the tests collected are those of the
  # units a tree uses.
  vm = define.collection {
    type = t.path;
  };

  /**
    The NixOS test in a `vm.test.nix`, under the name given. The file is a
    function of `lib`, `rhizome` and `root`, returning the test's machines
    as a `tree` and a `script` to drive them.

    # Type

    ```
    check :: String -> Path -> Module
    ```
  */
  lib.check =
    name: file:
    let
      written = t.validate "test.vm: ${name}" (t.from {
        tree = t.any;
        script = t.str;
      }) (import file { inherit lib rhizome root; });
    in
    {
      # A test is named by where it is, and a store path can't hold a slash.
      name = lib.replaceStrings [ "/" ] [ "-" ] name;
      nodes = test.lib.nodes written.tree;
      testScript = written.script;

      # What every machine in the lab has, that modules may rely on.
      defaults.imports = [
        inputs.colmena.nixosModules.deploymentOptions
        inputs.colmena.nixosModules.assertionModule
        inputs.agenix.nixosModules.default
      ];
    };
}
