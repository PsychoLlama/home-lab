# VM tests, and stand-ins for the datacenter and host scopes to write them
# with. A unit states its test beside what else it provides, and the test
# describes its machines as a tree, the same way the lab is described.
{
  lib,
  rhizome,
  nixpkgs,
  host,
  root,
  inputs,
  self,
  define,
  ...
}:

let
  t = rhizome.types;
  test = self;
  inherit (root) datacenter firewall network;
  inherit (root.services) logs;
  inherit (host) nixos;
in

{
  # A node of the test, by name. Reaches the root.
  node = define.collection {
    type = {
      name = host.name.type;
      module = t.module;
    };
  };

  # A datacenter holding only its name and networks, on UTC.
  datacenter = datacenter.scope.instance (input: {
    type = {
      name = t.default t.str "test";
      domain = t.default t.str "example.com";
      tailnet = t.default t.str "tailnet.example.com";
      networks = t.default t.attrs { };
    };

    includes = [
      (datacenter.networks (datacenter.lib.networks input.networks))

      (datacenter.zone {
        inherit (input) domain tailnet;
        datacenter = input.name;
      })

      (datacenter.timezone "Etc/UTC")

      # A test reads only what it is about.
      (rhizome.discard datacenter.networks)
      (rhizome.discard datacenter.zone)
      (rhizome.discard datacenter.timezone)
    ];
  });

  # A machine holding only what the test gives it, and letting in only
  # what that asks for: no baseline.
  host = host.scope.instance (input: {
    type = {
      name = host.name.type;

      # Needed only by units that tell others where the machine is. Null
      # for a machine that works out its own, with `network.static-ip`.
      address = t.default (t.optional network.address.type) "192.0.2.1";

      # Needed only by a machine that works out its own address: the
      # network it is on, and the interface.
      network = t.optional network.primary.type;
      interface = t.optional network.interface.type;
    };

    label = input.name;

    includes = [
      (host.name input.name)
      (lib.optional (input.address != null) (network.address input.address))
      (lib.optional (input.network != null) (network.primary input.network))
      (lib.optional (input.interface != null) (network.interface input.interface))
      firewall.unit
      test.collect

      # Few tests ship what a unit says of its log lines.
      (rhizome.discard logs.parse)
    ];
  });

  collect = define.component {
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
    The `nodes` of a NixOS test, from a tree of test hosts. `pkgs` is the
    set the test is built with, read by units as `pkgs.stable`.

    # Type

    ```
    nodes :: Pkgs -> Node | [Node] -> { [String] :: Module }
    ```
  */
  lib.nodes =
    pkgs: tree:
    let
      result =
        rhizome.eval
          {
            name = "test";
            scopes = [ nixpkgs.scope ];
          }
          [
            (nixpkgs.pkgs pkgs)

            # What `nixpkgs.options` reads, for sets built to match `pkgs`.
            (nixpkgs.host-platform pkgs.stdenv.hostPlatform.system)

            # Few units read them.
            (rhizome.discard nixpkgs.pkgs)
            (rhizome.discard nixpkgs.host-platform)

            tree
          ];
    in
    lib.listToAttrs (map (node: lib.nameValuePair node.name node.module) (result.collect test.node));

  # A VM test of the unit that states it: the path of a `vm.test.nix`
  # beside it. Reaches the root, so the tests collected are those of the
  # units a tree uses.
  vm = define.collection {
    type = t.path;
  };

  /**
    The NixOS test in a `vm.test.nix`, under the name given. The file is a
    function of `lib`, `pkgs`, `rhizome`, `host` and `root`, returning the test's
    machines as a `tree` and a `script` to drive them. `pkgs` is the set
    the test is built with.

    # Type

    ```
    check :: Pkgs -> String -> Path -> Module
    ```
  */
  lib.check =
    pkgs: name: file:
    let
      written =
        t.validate "test.vm: ${name}"
          (t.from {
            tree = t.any;
            script = t.str;
          })
          (
            import file {
              inherit
                lib
                pkgs
                rhizome
                host
                root
                ;
            }
          );
    in
    {
      # A test is named by where it is, and a store path can't hold a slash.
      name = lib.replaceStrings [ "/" ] [ "-" ] name;
      nodes = test.lib.nodes pkgs written.tree;
      testScript = written.script;

      # What every machine in the lab has, that modules may rely on.
      defaults.imports = [
        inputs.colmena.nixosModules.deploymentOptions
        inputs.colmena.nixosModules.assertionModule
        inputs.agenix.nixosModules.default
      ];
    };
}
