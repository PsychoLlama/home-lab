{ units, define, ... }:

let
  inherit (units.platform)
    home
    nixos
    test
    user
    ;
in

{
  unit = define.unit {
    provides = [
      (test.lib.vm "home" {
        tree = test.datacenter { } [
          (test.host { name = "machine"; } [
            (user.instance { name = "root"; } [
              (home.file {
                path = ".config/app/config";
                source = pkgs: pkgs.writeText "config" "root";
              })
            ])

            (user.instance { name = "alice"; } [
              (home.file {
                path = ".config/app/kept";
                source = ./link.nu;
              })

              (home.file {
                path = "dropped";
                source = pkgs: pkgs.writeText "dropped" "dropped";
              })
            ])

            (nixos.module (
              { pkgs, ... }:
              {
                users.users.alice.isNormalUser = true;
                environment.systemPackages = [ pkgs.unstable.nushell ];

                # To run by hand, against manifests the test writes.
                environment.etc."link.nu".source = ./link.nu;
              }
            ))
          ])
        ];

        script = ''
          import json

          machine.wait_for_unit("multi-user.target")

          def link(entries, version=1):
            """Applies a manifest of links to alice's home, as she would."""
            manifest = {
              "version": version,
              "entries": {path: {"type": "symlink", "source": source} for path, source in entries.items()},
            }

            machine.succeed(f"cat > /tmp/manifest.json <<'EOF'\n{json.dumps(manifest)}\nEOF")
            status, _ = machine.execute("runuser -u alice -- nu /etc/link.nu /tmp/manifest.json /home/alice")
            return status

          with subtest("Files are linked when the system activates"):
            assert machine.succeed("cat /root/.config/app/config") == "root"
            assert machine.succeed("cat /home/alice/dropped") == "dropped"

            kept = machine.succeed("readlink /home/alice/.config/app/kept").strip()
            assert kept.startswith("/nix/store/"), kept

          with subtest("Links belong to the user"):
            owners = machine.succeed("stat -c %U /home/alice/dropped /home/alice/.config/app").split()
            assert owners == ["alice", "alice"], owners

          with subtest("A file no longer declared is removed"):
            assert link({".config/app/kept": kept}) == 0
            machine.succeed("test -L /home/alice/.config/app/kept")
            machine.fail("test -e /home/alice/dropped")

          with subtest("A link is replaced when its source changes"):
            assert link({".config/app/kept": "/nix/store/other"}) == 0
            assert machine.succeed("readlink /home/alice/.config/app/kept").strip() == "/nix/store/other"

          with subtest("A link left by another tool is taken over"):
            machine.succeed("runuser -u alice -- ln -s /nix/store/home-manager-files/old /home/alice/old")
            assert link({"old": kept}) == 0
            assert machine.succeed("readlink /home/alice/old").strip() == kept

          with subtest("A file in the way stops everything"):
            machine.succeed("runuser -u alice -- sh -c 'echo mine > /home/alice/mine'")
            assert link({"mine": kept, "new": kept}) != 0
            assert machine.succeed("cat /home/alice/mine") == "mine\n"

            # Neither the rest of the manifest nor the removals were applied.
            machine.fail("test -e /home/alice/new")
            machine.succeed("test -L /home/alice/old")

          with subtest("A removed file the user replaced is left alone"):
            machine.succeed("runuser -u alice -- sh -c 'rm /home/alice/old && echo mine > /home/alice/old'")
            assert link({}) == 0
            assert machine.succeed("cat /home/alice/old") == "mine\n"

          with subtest("A manifest from the future is refused"):
            assert link({"future": kept}, version=2) != 0
            machine.fail("test -e /home/alice/future")
        '';
      })
    ];
  };
}
