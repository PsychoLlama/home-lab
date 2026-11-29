set indentation := "  "
set default-list

# Infrastructure recipes live in `terraform/justfile`.
mod terraform

# Format the codebase.
fmt:
  treefmt

# Check formatting without applying changes.
fmt-check:
  treefmt --fail-on-change

# Run a VM test by name: the `vm.test.nix` of a unit the lab uses.
test expr:
  @nix run ".#checks.$(nix eval --impure --raw --expr builtins.currentSystem).{{ expr }}.driver"

# Run the `*.test.nix` unit tests, or only those in a specific file.
test-unit file="":
  nix-unit --quiet --flake '.#libTests{{ if file == "" { "" } else { "." + '"' + file + '"' } }}'

# Draw how the lab's units are connected, as `nova.svg`.
graph:
  nix eval --raw '.#graphs.nova' | nix shell nixpkgs#graphviz -c dot -Tsvg > nova.svg

# Update all flake inputs.
update:
  nix flake update

# Run all checks.
check:
  just fmt-check
  nix flake check
