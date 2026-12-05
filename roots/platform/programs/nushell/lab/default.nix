# `lab`: what a machine can be asked to do by hand, as one Nushell
# module in root's shell. Anything may add a command to it. Run
# `help modules lab` to see them.
#
# Only a shell that reads `config.nu` has it. Over SSH that takes
# `nu --login --commands 'lab version'`.
{
  lib,
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  lab = self;
  inherit (root.pkgs) stable;
  inherit (root.programs) nushell;
in

{
  # A command of `lab`, and every command under it: `lab <name> ...`.
  # The source is a Nushell module. Its `main` is `lab <name>`, and what
  # it does not export stays its own.
  command = define.collection {
    scope = host.scope;

    type = {
      name = t.str;
      source = t.path;
    };

    combine =
      entries:
      let
        commands = map (entry: entry.value) entries;
        names = map (command: command.name) commands;
      in
      lib.throwIfNot (lib.allUnique names) "lab: a command is stated twice: ${toString names}" commands;
  };

  unit = define.group {
    includes = [
      (lab.command {
        name = "version";
        source = ./version.nu;
      })

      lab.module
    ];
  };

  # The module, of every command stated. Kept apart from `unit`, which
  # states one: a component cannot add to what it reads.
  module = define.component {
    uses = {
      inherit stable;
      commands = lab.command;
    };

    provides =
      { stable, commands }:
      [
        # Nushell names a module after its directory.
        (nushell.config (
          let
            module = stable.linkFarm "lab-module" (
              [
                {
                  name = "lab/mod.nu";

                  path = stable.writeText "mod.nu" (
                    lib.concatLines (
                      [ (lib.readFile ./mod.nu) ] ++ map (command: "export use ${command.name}.nu *") commands
                    )
                  );
                }
              ]
              ++ map (command: {
                name = "lab/${command.name}.nu";
                path = command.source;
              }) commands
            );
          in
          "use ${module}/lab"
        ))
      ];
  };
}
