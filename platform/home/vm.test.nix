{ units, ... }:

let
  inherit (units)
    home
    nixos
    test
    user
    ;
in

{
  tree = test.datacenter { } [
    (test.host { name = "machine"; } [
      (user.instance { name = "root"; } [
        (home.file {
          path = ".config/app/config";
          source = pkgs: pkgs.writeText "config" "root";
        })
      ])

      (user.instance { name = "alice"; } [
        (home.xdg.config.file {
          path = "app/kept";
          source = ./link.nu;
        })

        (home.file {
          path = "dropped";
          source = pkgs: pkgs.writeText "dropped" "dropped";
        })
      ])

      (nixos.module (
        { lib, pkgs, ... }:
        {
          users.users.alice.isNormalUser = true;

          # A generation where root's file says something else. Only the
          # tree differs: what is declared, and so the manifest, is the same.
          specialisation.changed.configuration = {
            environment.etc."home-files/root".source = lib.mkForce (
              pkgs.linkFarm "home-files-root" [
                {
                  name = ".config/app/config";
                  path = pkgs.writeText "config" "changed";
                }
              ]
            );
          };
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
      assert kept == "/etc/home-files/alice/.config/app/kept", kept

    with subtest("Links belong to the user"):
      owners = machine.succeed("stat -c %U /home/alice/dropped /home/alice/.config/app").split()
      assert owners == ["alice", "alice"], owners

    with subtest("A new generation changes a file and leaves its link alone"):
      link_before = machine.succeed("stat -c '%i %N' /root/.config/app/config")
      machine.succeed("/run/current-system/specialisation/changed/bin/switch-to-configuration test")

      assert machine.succeed("cat /root/.config/app/config") == "changed"
      assert machine.succeed("stat -c '%i %N' /root/.config/app/config") == link_before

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

    def recorded():
      """The paths the linker believes it has linked."""
      state = machine.succeed("cat /home/alice/.local/state/home-files/manifest.json")
      return sorted(json.loads(state)["entries"])

    with subtest("Directories left empty are removed"):
      assert link({"deep/er/file": kept}) == 0
      assert link({}) == 0
      machine.fail("test -e /home/alice/deep")

    with subtest("A step that fails is not recorded, and the rest are"):
      machine.succeed("runuser -u alice -- sh -c 'mkdir /home/alice/locked && chmod 555 /home/alice/locked'")
      assert link({"locked/file": kept, "fine": kept}) != 0
      machine.succeed("test -L /home/alice/fine")
      assert recorded() == ["fine"], recorded()

      machine.succeed("chmod 755 /home/alice/locked")
      assert link({"locked/file": kept, "fine": kept}) == 0
      assert recorded() == ["fine", "locked/file"], recorded()

    with subtest("A removal that fails is tried again"):
      machine.succeed("chmod 555 /home/alice/locked")
      assert link({}) != 0
      machine.fail("test -e /home/alice/fine")
      assert recorded() == ["locked/file"], recorded()

      machine.succeed("chmod 755 /home/alice/locked")
      assert link({}) == 0
      machine.fail("test -e /home/alice/locked/file")
      assert recorded() == [], recorded()

    with subtest("A manifest from the future is refused"):
      assert link({"future": kept}, version=2) != 0
      machine.fail("test -e /home/alice/future")
  '';
}
