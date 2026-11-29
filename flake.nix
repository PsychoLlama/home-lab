{
  description = "Hobbyist home lab";

  inputs = {
    systems.url = "github:nix-systems/default";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

    colmena = {
      url = "github:zhaofengli/colmena";
      inputs = {
        nixpkgs.follows = "nixpkgs-unstable";
        stable.follows = "nixpkgs";
        flake-utils.inputs.systems.follows = "systems";
      };
    };

    rhizome = {
      url = "github:PsychoLlama/rhizome.nix";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        systems.follows = "systems";
      };
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs:

    let
      inherit (inputs) self;
      inherit (inputs.nixpkgs) lib;

      rhizome = inputs.rhizome.lib;

      # What a machine can be given, knowing nothing of this lab.
      platform = rhizome.load ./platform { inherit inputs lib rhizome; };

      # This lab, built from the platform.
      nova = rhizome.load ./nova {
        inherit
          inputs
          lib
          rhizome
          platform
          ;
      };

      # The datacenter, evaluated once. Everything about it is read from here.
      lab = rhizome.eval { name = "home-lab"; } nova.unit;

      # What the graph prints for a box or an edge: the name without what is
      # the same everywhere. `hosts.instance[nas-001]` is `hosts[nas-001]`, and
      # `services.ntfy.unit` is `services.ntfy`.
      display =
        { address, label }:
        let
          parts =
            address.path
            ++ lib.optional (
              !lib.elem address.name [
                "unit"
                "instance"
              ]
            ) address.name;

          name = lib.concatStringsSep "." parts;
        in
        if label == null then name else "${name}[${label}]";

      machines = lib.listToAttrs (
        map (machine: lib.nameValuePair machine.name machine) (lab.collect platform.nixos.machine)
      );

      # The only place that knows how nixpkgs is instantiated for this lab.
      loadPkgs =
        system:
        import inputs.nixpkgs {
          inherit system;
          overlays = [ self.overlays.unstable-packages ];
        };

      packages = lib.genAttrs (import inputs.systems) loadPkgs;
      eachSystem = lib.flip lib.mapAttrs packages;

      # Tests live beside the file they cover: `foo.nix` is tested by
      # `foo.test.nix`. Each receives what its neighbours do: `units` is the
      # root it sits in.
      testsIn =
        root: args:
        map (file: lib.nameValuePair (fromRoot file) (import file ({ inherit lib rhizome; } // args))) (
          lib.filter (file: lib.hasSuffix ".test.nix" (toString file) && baseNameOf file != "vm.test.nix") (
            lib.filesystem.listFilesRecursive root
          )
        );

      # A path from the repo root. Unit tests are keyed by their file, so
      # nix-unit reports failures as `<path>.<case>`, and VM tests by their
      # directory.
      fromRoot = file: lib.removePrefix "./" (lib.path.removePrefix ./. file);
    in

    {
      # Add `pkgs.unstable` to the package set.
      overlays.unstable-packages = final: prev: {
        unstable = import inputs.nixpkgs-unstable {
          inherit (prev.stdenv.hostPlatform) system;
          inherit (prev) config;
        };
      };

      colmena = lib.mapAttrs (_: machine: { imports = machine.modules; }) machines // {
        meta = {
          description = self.terraform.lab.domain;

          # This value is required, but I want host to specify it instead.
          # By selecting an intentionally wrong value they are forced to
          # override it; Bad things will happen if they do not.
          nixpkgs = loadPkgs "riscv64-linux";

          # Match each host with the packages for its architecture.
          nodeNixpkgs = lib.mapAttrs (_: machine: packages.${machine.system}) machines;
        };
      };

      # Workaround for unlocked inputs in pure evaluations using newer
      # versions of Nix. Supports Colmena's `--experimental-flake-eval` flag.
      # See: https://github.com/zhaofengli/colmena/issues/202
      colmenaHive = inputs.colmena.lib.makeHive self.colmena;

      # What Terraform reads, as data. `packages.terraform-config` is the file.
      terraform = lab.collect nova.terraform.config;

      # Who decrypts each secret, by file: the admin key, and the machines
      # that use it. Read by `secrets.nix`.
      secrets = lib.mapAttrs (
        _: entries: [ nova.hosts.values.keys.admin ] ++ lib.concatMap (entry: entry.keys) entries
      ) (lib.groupBy (entry: fromRoot entry.file) (lab.collect platform.secrets.recipients));

      # Who writes what to whom, as Graphviz. See `just graph`.
      graphs.nova = rhizome.render.dot { inherit display; } lab.routes;

      # The unit test suite as data, for `nix-unit --flake .#libTests`.
      libTests = lib.listToAttrs (
        testsIn ./platform { units = platform; }
        ++ testsIn ./nova {
          inherit platform;
          units = nova;
        }
      );

      packages = eachSystem (
        _: pkgs: {
          # What the lab's machines say about themselves, as JSON for Terraform.
          terraform-config = (pkgs.formats.json { }).generate "terraform-config.json" self.terraform;
        }
      );

      # Virtual machine tests of the units the lab uses. A unit states its
      # test as `test.vm ./vm.test.nix`, and the check is named by the
      # directory holding it: `platform/services/dhcp`. A unit on several
      # machines states its test on every one, so each is taken once.
      checks = eachSystem (
        _: pkgs:
        lib.listToAttrs (
          map (
            file:
            let
              name = fromRoot (dirOf file);
            in
            lib.nameValuePair name (pkgs.testers.runNixOSTest (platform.test.lib.check name file))
          ) (lib.unique (lab.collect platform.test.vm))
        )
      );

      devShells = eachSystem (
        system: pkgs: {
          default = pkgs.mkShell {
            packages = [
              inputs.agenix.packages.${system}.default
              inputs.colmena.packages.${system}.colmena
              pkgs.unstable.just
              pkgs.unstable.mcp-grafana
              pkgs.unstable.nix-unit
              pkgs.unstable.nixVersions.latest
              pkgs.unstable.nixfmt
              pkgs.unstable.opentofu
              pkgs.unstable.ruff
              pkgs.unstable.treefmt
            ];

            RHIZOME_SKILL = inputs.rhizome.skills.default;
          };
        }
      );
    };
}
