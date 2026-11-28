# Someone who logs in to a machine. What is written inside is theirs alone:
# their files, and the programs set up for them.
{
  types,
  units,
  self,
  define,
  ...
}:

{
  scope = define.scope { };

  # The account's name. It is not created here: it must exist on the host.
  name = define.fact {
    scope = self.scope;
    type = types.str;
  };

  instance = self.scope.instance (input: {
    label = input.name;
    type.name = self.name.type;

    includes = [
      (self.name input.name)
      units.platform.home.unit
    ];
  });
}
