inputs:

let
  inherit (inputs) self;
  inherit (inputs.nixpkgs) lib;

  rhizome = inputs.rhizome.lib;
  units = rhizome.load ./units { inherit inputs lib; };

  # The whole lab, evaluated once. Everything about it is read from here.
  lab = rhizome.eval { } units.nova.unit;

  machines = lib.listToAttrs (
    map (machine: lib.nameValuePair machine.name machine) (lab.collect units.platform.nixos.machine)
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

  # Every `vm-test` a unit exports, named for the unit. Definitions are
  # passed over: only plain attrsets are searched.
  vm-tests =
    let
      search =
        path: value:
        if !lib.isAttrs value || value ? kind || value ? __functor || lib.isDerivation value then
          [ ]
        else if value ? vm-test then
          [ (lib.nameValuePair (lib.last path) value.vm-test) ]
        else
          lib.concatLists (lib.mapAttrsToList (name: search (path ++ [ name ])) value);
    in
    lib.listToAttrs (search [ ] units);

  # Tests live beside the file they cover: `foo.nix` is tested by
  # `foo.test.nix`.
  testFiles = lib.filter (file: lib.hasSuffix ".test.nix" (toString file)) (
    lib.concatMap lib.filesystem.listFilesRecursive [
      ./modules
      ./units
    ]
  );

  # Keyed by the test file's path from the repo root, so nix-unit reports
  # failures as `<path>.<case>`.
  testName = file: lib.removePrefix "./" (lib.path.removePrefix ./. file);
in

{
  nixosModules.nixos-platform = ./modules/platforms/nixos;
  homeModules.home-manager-platform = ./modules/platforms/home-manager;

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
  terraform = lab.collect units.platform.terraform.config;

  # Which machines decrypt each secret, by file. Read by `secrets.nix`.
  secrets = lib.mapAttrs (_: lib.concatMap (entry: entry.keys)) (
    lib.groupBy (entry: entry.file) (lab.collect units.platform.secrets.recipients)
  );

  # Who writes what to whom, as Graphviz. See `just graph`.
  graphs.lab = rhizome.graph.dot lab.routes;

  # The unit test suite as data, for `nix-unit --flake .#libTests`.
  libTests = lib.listToAttrs (
    map (file: lib.nameValuePair (testName file) (import file { inherit lib rhizome units; })) testFiles
  );

  packages = eachSystem (
    _: pkgs: {
      # What the lab's machines say about themselves, as JSON for Terraform.
      terraform-config = (pkgs.formats.json { }).generate "terraform-config.json" self.terraform;
    }
  );

  # Virtual machine tests. A unit exports one as `vm-test`.
  checks = eachSystem (
    _: pkgs:
    lib.mapAttrs (_: pkgs.testers.runNixOSTest) vm-tests
    // {
      dns = import ./modules/platforms/nixos/tests {
        inherit pkgs inputs units;
      } ./modules/platforms/nixos/tests/dns.nix;
    }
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
          pkgs.unstable.treefmt
        ];
      };
    }
  );
}
