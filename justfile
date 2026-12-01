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

# Run the `vm.test.nix` in a directory: `just test roots/platform/services/dhcp`.
test path:
    @nix run '.#checks.'"$(nix eval --impure --raw --expr builtins.currentSystem)"'."{{ trim_end_match(path, "/") }}".driver'

# Run the `*.test.nix` unit tests, or only those in a specific file.
test-unit file="":
    nix-unit --quiet --flake '.#libTests{{ if file == "" { "" } else { "." + '"' + file + '"' } }}'

# Draw how the lab's units are connected, as `nova.svg`.
graph:
    nix build '.#graph' --out-link nova.svg

# Update all flake inputs and pinned container images.
update: update-images
    nix flake update

# Pin the latest container images by digest. Downloads each one.
update-images:
    #!/usr/bin/env bash
    set -euo pipefail

    pin="$(nix-prefetch-docker --quiet --json --os linux --arch arm64 \
      --image-name jacobalberty/unifi --image-tag latest --final-image-tag pinned)"

    echo "$pin" > roots/platform/services/wifi/image.json

# Run all checks.
check:
    just fmt-check
    nix flake check
