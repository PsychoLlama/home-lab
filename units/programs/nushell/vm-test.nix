{ units, define, ... }:

let
  inherit (units.platform) test user;
  inherit (units.programs) nushell starship;
in

{
  unit = define.unit {
    provides = [
      (test.lib.vm "nushell" {
        tree = test.datacenter { } [
          (test.host { name = "machine"; } [
            # As root gets it on every machine.
            (user.instance { name = "root"; } [
              nushell.unit
              starship.unit
            ])
          ])
        ];

        script = ''
          machine.wait_for_unit("multi-user.target")

          # Fails if either config file has an error. Starship draws nothing
          # on the dumb terminal the test driver has.
          shell = "HOME=/root TERM=xterm nu --login --commands"

          with subtest("Nushell starts with the lab's config"):
            assert machine.succeed(f"{shell} '$env.config.edit_mode'").strip() == "vi"

          with subtest("The lab's library is loaded"):
            machine.succeed(f"{shell} 'lab'")

          with subtest("Starship draws the prompt"):
            machine.succeed(f"{shell} '$env.STARSHIP_CONFIG | open | get format'")

            # An interactive shell sets these before drawing each prompt.
            state = "$env.CMD_DURATION_MS = 0; $env.LAST_EXIT_CODE = 0"
            prompt = machine.succeed(f"{shell} '{state}; do $env.PROMPT_COMMAND'")
            assert "machine" in prompt, prompt
        '';
      })
    ];
  };
}
