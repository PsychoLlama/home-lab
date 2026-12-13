#!/usr/bin/env bash
set -euo pipefail

manifest="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/manifest.json"
image=$(jq -r .imageName "$manifest")

# The newest 8.0, and never the major after it: MongoDB does not move its
# data between majors by itself, and the controller says which it accepts.
# Downloads the image: its hash is of what was unpacked.
pin=$(nix-prefetch-docker --quiet --json --os linux --arch arm64 \
  --image-name "$image" --image-tag 8.0 --final-image-tag pinned)

echo "$pin" > "$manifest"
echo "Updated $image to $(jq -r .imageDigest "$manifest")"
