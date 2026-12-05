{ host, root, ... }:

let
  inherit (root) home test;
  inherit (host) nixos;
  inherit (root.programs) nushell starship;
in

{
  tree = test.datacenter { } [
    (test.host { name = "machine"; } [
      # As root gets it on every machine.
      (home.instance { name = "root"; } [
        nushell.unit
        nushell.lab.unit
        starship.unit
      ])

      # As a host records it. This one has no nixpkgs revision.
      (nixos.module {
        system.systemBuilderCommands = ''
          echo '{"config":"abc123","nixpkgs":null}' > $out/revisions.json
        '';
      })
    ])
  ];

  script = ''
    import json

    machine.wait_for_unit("multi-user.target")

    # Fails if either config file has an error. Starship draws nothing
    # on the dumb terminal the test driver has.
    shell = "HOME=/root TERM=xterm nu --login --commands"

    with subtest("Nushell starts with the lab's config"):
      assert machine.succeed(f"{shell} '$env.config.edit_mode'").strip() == "vi"

    with subtest("The lab's library is loaded"):
      machine.succeed(f"{shell} 'lab'")

    with subtest("The system's revisions are reported"):
      def version():
        return json.loads(machine.succeed(f"{shell} 'lab version | to json'"))

      # A test machine has no profile: nothing here would survive a reboot.
      revisions = {"config": "abc123", "nixpkgs": None}
      assert version() == {"activation": "test", "needs-reboot": True, "running": revisions, "booted": revisions}, version()

    with subtest("A system that is the boot default was switched to"):
      machine.succeed("ln -s $(readlink -f /run/current-system) /nix/var/nix/profiles/system")
      assert version() == {"activation": "switch", "needs-reboot": False, "running": revisions, "booted": revisions}, version()

    with subtest("Starship draws the prompt"):
      machine.succeed(f"{shell} '$env.STARSHIP_CONFIG | open | get format'")

      # An interactive shell sets these before drawing each prompt.
      state = "$env.CMD_DURATION_MS = 0; $env.LAST_EXIT_CODE = 0"
      prompt = machine.succeed(f"{shell} '{state}; do $env.PROMPT_COMMAND'")
      assert "machine" in prompt, prompt
      assert "test." in prompt, prompt
  '';
}
