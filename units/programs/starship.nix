{ units, define, ... }:

let
  inherit (units.platform) nixos;
  inherit (units.programs) nushell;
in

{
  unit = define.unit {
    provides = [
      (nixos.module (
        { pkgs, ... }:
        {
          environment.systemPackages = [ pkgs.unstable.starship ];
        }
      ))

      # Nushell is the only shell here, so the prompt is set up in its config
      # rather than through `programs.starship`, which knows bash, zsh and fish.
      (nushell.config (
        pkgs:

        let
          inherit (pkgs) lib;

          init = pkgs.runCommand "starship-init.nu" { } ''
            ${lib.getExe pkgs.unstable.starship} init nu > "$out"
          '';

          settings = (pkgs.formats.toml { }).generate "starship.toml" {
            add_newline = false;

            ### LEFT SIDE ###
            format = lib.concatStrings [
              "$env_var"
              "$hostname"
              " "
              "$directory"
              " "
              "$character"
            ];

            env_var.DATACENTER = {
              description = "Current datacenter";
              format = "[$env_value.]($style)";
              style = "dimmed white";
            };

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
