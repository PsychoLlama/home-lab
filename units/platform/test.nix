# Stand-ins for the datacenter and host scopes, for VM tests. A test
# describes its machines as a tree, the same way the lab is described, and
# gets back a module per node.
{
  lib,
  rhizome,
  units,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) datacenter host nixos;
in

rhizome.unit "test" (test: {
  # A node of the test, by name. Reaches the root.
  node = rhizome.channel {
    merge = rhizome.merge.list;

    type = {
      name = host.name.type;
      module = t.any;
    };
  };

  # A datacenter holding only its networks.
  datacenter = datacenter.level.scope (cfg: {
    type.networks = t.default t.attrs { };
    config = [ (datacenter.networks (lib.mapAttrs datacenter.lib.network cfg.networks)) ];
  });

  # A machine holding only what the test gives it: no baseline.
  host = host.level.scope (cfg: {
    type.name = host.name.type;
    label = cfg.name;

    config = [
      (host.name cfg.name)
      test.collect
    ];
  });

  collect = rhizome.component {
    uses = {
      inherit (host) name;
      entries = nixos.module;
    };

    config =
      { name, entries }:
      [
        (test.node {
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
  nodes =
    tree:
    lib.listToAttrs (
      map (node: lib.nameValuePair node.name node.module) ((rhizome.eval { } tree).collect test.node)
    );
})
