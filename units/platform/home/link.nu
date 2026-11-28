use std/log

# The manifest format this understands.
const VERSION = 1

# Links to these were made by Nix, by us or by something before us. One can
# always be replaced, since what it points to can always be had again.
const STORE = "/nix/store/"

# Where the last manifest applied is kept, relative to the home directory.
const STATE = ".local/state/home-files/manifest.json"

# What a path links to, or null when it isn't a link.
def link-target [path: string] {
  if ($path | path type) == "symlink" {
    ^readlink $path | str trim --right --char "\n"
  }
}

# The entries of a manifest, as a table of `path` beside its description.
def entries [manifest: record] {
  $manifest.entries | transpose path entry | flatten entry
}

# What we are asked for. Anything not understood is an error, before
# anything is touched.
def load-wanted [manifest: path] {
  let wanted = open $manifest

  if $wanted.version != $VERSION {
    error make { msg: $"Manifest is version ($wanted.version), and this linker reads ($VERSION)" }
  }

  let entries = entries $wanted
  let unknown = $entries | where type != "symlink"

  if ($unknown | is-not-empty) {
    error make { msg: $"Don't know how to make: ($unknown | get type | uniq | str join ', ')" }
  }

  $entries
}

# What we left behind last time. Entries we don't understand were written
# by a newer linker, and are no longer ours to remove.
def load-applied [state: path] {
  if not ($state | path exists) { return [] }

  let applied = open $state

  if $applied.version != $VERSION {
    log warning $"Ignoring ($state): it is version ($applied.version)"
    return []
  }

  entries $applied | where type == "symlink"
}

# The steps that take the home directory from what was applied to what is
# wanted. Reads the disk and changes nothing.
#
# Each step is `{ op, target, source? }`, where `op` is one of:
#
# - `remove`: a link of ours that is no longer wanted.
# - `link`: nothing is there yet.
# - `replace`: a link made by Nix is there, pointing elsewhere.
# - `conflict`: something else is there. It can't be applied.
def plan [wanted: table, applied: table, home: path] {
  let removals = $applied
    | where path not-in $wanted.path
    | insert target {|entry| $home | path join $entry.path }
    # Only if it is still what we left there.
    | where {|entry| (link-target $entry.target) == $entry.source }
    | each {|entry| { op: remove, target: $entry.target } }

  let links = $wanted | each {|entry|
    let target = $home | path join $entry.path
    let current = link-target $target
    let step = { target: $target, source: $entry.source }

    if $current == $entry.source {
      null
    } else if not ($target | path exists --no-symlink) {
      { op: link, ...$step }
    } else if $current != null and ($current | str starts-with $STORE) {
      { op: replace, ...$step }
    } else {
      { op: conflict, ...$step }
    }
  }

  $removals ++ $links
}

# Carry out one step of a plan.
def apply [step: record] {
  match $step.op {
    remove => { rm $step.target }

    link => {
      mkdir ($step.target | path dirname)
      ^ln --symbolic $step.source $step.target
    }

    # Swapped in with a rename, so the file is never missing.
    replace => {
      ^ln --symbolic --force --no-target-directory $step.source $"($step.target).new"
      ^mv --no-target-directory $"($step.target).new" $step.target
    }
  }

  log info $"($step.op) ($step.target)"
}

# Make a home directory hold what a manifest describes.
#
# What the last manifest applied here described, and this one doesn't, is
# removed. Nothing is touched that Nix didn't put there: if such a file is
# in the way, it is reported and nothing at all is changed.
def main [
  manifest: path # What is wanted: `{ version, entries: { <path>: { type, source } } }`.
  home: path # The directory to fill.
  --dry-run # Print the plan and change nothing.
] {
  let state = $home | path join $STATE
  let steps = plan (load-wanted $manifest) (load-applied $state) $home

  if $dry_run {
    return $steps
  }

  let conflicts = $steps | where op == conflict

  if ($conflicts | is-not-empty) {
    for step in $conflicts {
      log error $"($step.target) is in the way, and was not put there by Nix"
    }

    exit 1
  }

  $steps | each {|step| apply $step }

  # Recorded last: a run that stopped halfway is planned again from what
  # is on disk.
  mkdir ($state | path dirname)
  open --raw $manifest | save --force $"($state).new"
  mv --force $"($state).new" $state
}
