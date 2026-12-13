# Everything the lab pins for itself, given a package set. Each has an
# `update.sh` that moves its pin: `just packages update` runs them all.
{ pkgs }:

{
  grafana-postgresql-datasource = pkgs.callPackage ./grafana-postgresql-datasource { };
  mongodb-image = pkgs.callPackage ./mongodb-image { };
  unifi-image = pkgs.callPackage ./unifi-image { };
}
