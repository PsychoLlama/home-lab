# The UniFi Network Controller's image, pinned by digest: a system is the
# same wherever and whenever it is built, and rolling one back brings its
# image back with it.
#
# The hash is of the arm64 image. Another architecture fails to build
# rather than run something that was never pinned.
{ lib, dockerTools }:

dockerTools.pullImage (lib.importJSON ./manifest.json)
