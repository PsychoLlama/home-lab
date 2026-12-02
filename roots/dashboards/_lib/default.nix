# How a dashboard is written down: `panels` to say what to show, `layout`
# to place them, `render` for the JSON Grafana stores.
{ lib, types }:

let
  layout = import ./layout.nix { inherit lib; };
in

import ./panels.nix { inherit types; }
// {
  inherit layout;
  render = import ./render.nix { inherit lib layout; };
}
