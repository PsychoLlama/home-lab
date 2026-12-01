# Someone who logs in to a machine. What is written inside is theirs alone:
# their files, and the programs set up for them.
{
  types,
  root,
  self,
  define,
  ...
}:

let
  user = self;
  inherit (root) home;
in

{
  scope = define.scope { };

  # The account's name. It is not created here: it must exist on the host.
  name = define.fact {
    scope = user.scope;
    type = types.str;
  };

  instance = user.scope.instance (input: {
    label = input.name;
    type.name = user.name.type;

    includes = [
      (user.name input.name)
      home.unit
    ];
  });
}
