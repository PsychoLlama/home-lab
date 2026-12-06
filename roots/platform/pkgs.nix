# The package sets, by release channel.
{
  inputs,
  nixpkgs,
  self,
  define,
  ...
}:

{
  # What everything is built from unless it says otherwise.
  stable = define.derived {
    scope = nixpkgs.scope;
    uses = { inherit (nixpkgs) pkgs; };
    value = { pkgs }: pkgs;
  };

  /**
    The unstable package set, shaped like the stable one: same system,
    overlays and `config`. For the few packages stable ships too old to
    use. Imported once for the machines sharing a package set, and only
    if one of them reads it.
  */
  unstable = define.derived {
    scope = nixpkgs.scope;
    uses = { inherit (nixpkgs) options; };
    value = { options }: import inputs.nixpkgs-unstable options;
  };

  # What `pkgs/` builds, against the stable set: what the lab pins for
  # itself, because nixpkgs has none or follows upstream too freely.
  custom = define.derived {
    scope = nixpkgs.scope;
    uses = {
      pkgs = self.stable;
    };
    value = import ../../pkgs;
  };
}
