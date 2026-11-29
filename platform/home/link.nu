use std/log

# The manifest format this reads and writes.
#
# Careful: the state saved in every home directory is in this format too.
# After a change here, a linker meeting state of another version ignores it
# and forgets every link it made, on upgrade and on rollback alike. A new
# `type`, or a new field with a default, needs no new version.
const VERSION = 1

# Links to these were made by Nix, by us or by something before us. One can
# always be replaced, since what it points to can always be had again.
#
# The second is where the system keeps each user's files, and where our own
# links point: `root` in `default.nix`.
const MANAGED = ["/nix/store/" "/etc/home-files/"]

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
# Each step is `{ op, path, target, source? }`, where `op` is one of:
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
    | each {|entry| { op: remove, path: $entry.path, target: $entry.target } }

  let links = $wanted | each {|entry|
    let target = $home | path join $entry.path
    let current = link-target $target
    let step = { path: $entry.path, target: $target, source: $entry.source }

    if $current == $entry.source {
      null
    } else if not ($target | path exists --no-symlink) {
      { op: link, ...$step }
    } else if $current != null and ($MANAGED | any {|prefix| $current | str starts-with $prefix }) {
      { op: replace, ...$step }
    } else {
      { op: conflict, ...$step }
    }
  }

  $removals ++ $links
}

# Carry out one step of a plan.
def apply [step: record, home: path] {
  match $step.op {
    remove => {
      rm $step.target

      # And the directories it leaves empty, up to the home directory.
      let parent = $step.path | path dirname

      if ($parent | is-not-empty) {
        cd $home
        ^rmdir --parents --ignore-fail-on-non-empty $parent
      }
    }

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
#
# A step that fails doesn't stop the others. What was done is recorded,
# what wasn't is tried again on the next run, and this run fails.
def main [
  manifest: path # What is wanted: `{ version, entries: { <path>: { type, source } } }`.
  home: path # The directory to fill.
  --dry-run # Print the plan and change nothing.
] {
  let state = $home | path join $STATE
  let wanted = load-wanted $manifest
  let applied = load-applied $state
  let steps = plan $wanted $applied $home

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

  let failed = $steps | where {|step|
    try {
      apply $step $home
      false
    } catch {|failure|
      log error $"Could not ($step.op) ($step.target): ($failure.msg)"
      true
    }
  }

  # What is there now: what was wanted, except where a step failed. There
  # it is still whatever was applied before, to be tried again next time.
  let present = ($wanted | where path not-in $failed.path) ++ ($applied | where path in $failed.path)

  mkdir ($state | path dirname)

  {
    version: $VERSION
    entries: ($present | each {|entry| [$entry.path ($entry | reject path)] } | into record)
  } | to json | save --force $"($state).new"

  mv --force $"($state).new" $state

  if ($failed | is-not-empty) {
    exit 1
  }
}
