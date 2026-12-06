# Grafana's PostgreSQL datasource. Grafana 13 stopped building it in, and
# nixpkgs has yet to package it. Grafana's own, and signed by them.
#
# The hash is of the arm64 build. Another architecture fails to build
# rather than run something that was never pinned.
{ lib, grafanaPlugins }:

let
  manifest = lib.importJSON ./manifest.json;
  inherit (manifest) plugin version hash;
in

grafanaPlugins.grafanaPlugin {
  pname = plugin;
  inherit version;

  packages.linux-arm64 = {
    url = "https://grafana.com/api/plugins/${plugin}/versions/${version}/download?os=linux&arch=arm64";
    inherit hash;
  };

  meta = {
    description = "Grafana's PostgreSQL datasource";
    license = lib.licenses.agpl3Only;
  };
}
