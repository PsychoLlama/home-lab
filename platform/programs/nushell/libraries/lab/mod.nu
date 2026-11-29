# Management utils deployed to each host.

# Show module help.
export def main [] {
  help modules lab
}

# A revision recorded in the running system, or null if it has none.
def revision [name: string] {
  let file = $"/run/current-system/($name)"

  if ($file | path exists) {
    open --raw $file | str trim
  }
}

# The revisions the running system was built from.
export def version [] {
  {
    config: (revision configuration-revision)
    nixpkgs: (revision nixpkgs-revision)
  }
}
