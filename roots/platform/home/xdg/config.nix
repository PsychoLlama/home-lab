# Files of a program's config: what it reads from `.config`.
{
  user,
  root,
  define,
  ...
}:

let
  inherit (root) home;
in

{
  # As `home.file`, with `path` taken from `.config`.
  file = define.collection {
    scope = user.scope;
    type = home.file.type;
  };
}
