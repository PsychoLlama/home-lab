#!/usr/bin/env bash
set -euo pipefail

manifest="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/manifest.json"
plugin=$(jq -r .plugin "$manifest")
api="https://grafana.com/api/plugins/$plugin"

version=$(curl --fail --silent "$api" | jq -er .version)

# Grafana records the digest of each build. The lab's machines are arm64.
digest=$(curl --fail --silent "$api/versions/$version" \
  | jq -er '.packages["linux-arm64"].sha256')

hash=$(nix hash convert --hash-algo sha256 --to sri "$digest")

tmp=$(mktemp)
jq --arg version "$version" --arg hash "$hash" \
  '.version = $version | .hash = $hash' "$manifest" > "$tmp"

mv "$tmp" "$manifest"
echo "Updated $plugin to $version"
