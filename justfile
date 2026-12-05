set indentation := "  "
set default-list

# Infrastructure recipes live in `terraform/justfile`.
mod terraform

# Build each host's system on that host: all of them, or `--host` alone.
[arg("host", long="host")]
build host="": (rebuild "build" host)

# Activate it too: `just deploy test`, `just deploy switch --host rpi4-001`.
[arg("mode", pattern="test|switch")]
[arg("host", long="host")]
deploy mode host="": (rebuild mode host)

# Hosts are rebuilt at once, each line of output under its host's name.
[private]
rebuild action host:
  #!/usr/bin/env bash
  set -euo pipefail

  hosts="{{ host }}"

  if [ -z "$hosts" ]; then
    hosts="$(nix eval --raw '.#nixosConfigurations' --apply 'hosts: toString (builtins.attrNames hosts)')"
  fi

  jobs=()

  for name in $hosts; do
    nixos-rebuild "{{ action }}" --flake ".#$name" --no-reexec \
      --build-host "root@$name" --target-host "root@$name" \
      2>&1 | sed --unbuffered "s/^/[$name] /" &

    jobs+=("$!")
  done

  failed=0

  for job in "${jobs[@]}"; do
    wait "$job" || failed=1
  done

  exit "$failed"

# Edit a secret with `-e <file>`, print it with `-d <file>`, or re-encrypt all with `-r`. Run `unlock` first.
secrets +args:
  @agenix --identity "$XDG_RUNTIME_DIR/age/admin" {{ args }}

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
