# Infrastructure recipes live in `terraform/justfile`.
mod terraform

# List the recipes.
[private]
default:
    @just --list

# Format the codebase.
fmt:
    treefmt

# Check formatting without applying changes.
fmt-check:
    treefmt --fail-on-change

# Run the `vm.test.nix` in a directory: `just test platform/services/dhcp`.
test path:
    @nix run '.#checks.'"$(nix eval --impure --raw --expr builtins.currentSystem)"'."{{ trim_end_match(path, "/") }}".driver'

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
