{
  lib,
  host,
  root,
  define,
  ...
}:

let
  inherit (root) datacenter;
  inherit (host) nixos;
  inherit (root.pkgs) stable;
  inherit (root.programs) nushell;
in

{
  unit = define.component {
    uses = {
      inherit stable;
      inherit (datacenter) zone;
    };

    provides = { stable, zone }: [
      (nixos.module (
        { pkgs, ... }:
        {
          environment.systemPackages = [ pkgs.starship ];
        }
      ))

      # Nushell is the only shell here, so the prompt is set up in its config
      # rather than through `programs.starship`, which knows bash, zsh and fish.
      (nushell.config (
        let
          init = stable.runCommand "starship-init.nu" { } ''
            ${lib.getExe stable.starship} init nu > "$out"
          '';

          settings = (stable.formats.toml { }).generate "starship.toml" {
            add_newline = false;

            ### LEFT SIDE ###
            format = lib.concatStrings [
              "[${zone.datacenter}.](dimmed white)"
              "$hostname"
              " "
              "$directory"
              " "
              "$character"
            ];

            hostname = {
              ssh_only = false;
              ssh_symbol = "";
              format = "[$hostname]($style)";
              style = "white";
            };

            directory = {
              format = "[$path]($style)";
              truncation_length = 1;
              style = "blue";
            };

            ### RIGHT SIDE ###
            right_format = "$time";

            time = {
              format = "[$time]($style)";
              style = "dimmed white";
              utc_time_offset = "0";
              disabled = false;
            };
          };
        in

        ''
          $env.STARSHIP_CONFIG = "${settings}"
          use ${init}
        ''
      ))
    ];
  };
}
