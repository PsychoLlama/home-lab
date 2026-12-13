# MongoDB's image, pinned by digest, for the UniFi Network Controller to
# keep what it knows in. See `unifi-image`, which is pinned the same way.
#
# The hash is of the arm64 image, which needs ARMv8.2 or newer.
{ lib, dockerTools }:

dockerTools.pullImage (lib.importJSON ./manifest.json)
