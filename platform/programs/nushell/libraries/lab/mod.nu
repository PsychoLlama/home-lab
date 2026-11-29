# Management utils deployed to each host.

# Show module help.
export def main [] {
  help modules lab
}

# What is active now, what the next boot starts, and what this boot started.
const RUNNING = "/run/current-system"
const DEFAULT = "/nix/var/nix/profiles/system"
const BOOTED = "/run/booted-system"

# The revisions a system was built from, or nulls if it recorded none.
def revisions [system: path] {
  let file = $system | path join revisions.json

  if ($file | path exists) {
    open $file
  } else {
    { config: null, nixpkgs: null }
  }
}

# Whether two systems start the same kernel. Switching between two that
# don't leaves the old kernel running.
def same-kernel [a: path, b: path] {
  [kernel initrd kernel-modules] | all {|part|
    ($a | path join $part | path expand) == ($b | path join $part | path expand)
  }
}

# What this machine is running, and whether it would still be after a reboot.
#
# - `activation`: `switch` if the running system is the one the next boot
#   starts, `test` if a reboot would leave it.
# - `needs-reboot`: the next boot starts a kernel other than the running one.
# - `running`: the revisions of the running system.
# - `booted`: the revisions this boot started with.
export def version [] {
  {
    activation: (if ($RUNNING | path expand) == ($DEFAULT | path expand) { "switch" } else { "test" })
    needs-reboot: (not (same-kernel $BOOTED $DEFAULT))
    running: (revisions $RUNNING)
    booted: (revisions $BOOTED)
  }
}
