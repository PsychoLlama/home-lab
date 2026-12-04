# The tailnet's policy, worked out from who is on it and who was let
# through to whom.
#
# The tailnet knows each machine by one tag, which says who it is and
# nothing else: `tag:host.nas-001`. Its key carries the tag, so no machine
# can claim another's. What a machine does, its roles, never reaches the
# tailnet. They are resolved here into the machines that hold them, so a
# role changing hands is a new policy and nothing else.
{
  lib,
  types,
  self,
  ...
}:

let
  t = types;
  policy = self;
  inherit (policy.lib) tag resolve;
in

{
  vars = {
    # The role of a machine that offers a way out to the internet.
    exit-node = "exit-node";

    # `host` for a machine Nix manages, `device` for one it does not.
    kind = t.enum [
      "host"
      "device"
    ];

    # Who a grant is from, or to. Exactly one field is given.
    party = {
      # One machine or device, by name.
      node = t.optional t.str;

      # Every one holding the role.
      role = t.optional t.str;

      # Every one of the kind.
      kind = t.optional policy.vars.kind;

      # Everyone on the tailnet.
      everyone = t.default t.bool false;
    };
  };

  lib = {
    /**
      The tag a machine or device is known to the tailnet by.

      # Type

      ```
      tag :: { kind :: String, name :: String, ... } -> String
      ```
    */
    tag = node: "tag:${node.kind}.${node.name}";

    /**
      Whom a party names, as the tailnet writes them. Throws for a party
      naming nobody: it is always a typo, and would grant nothing.

      # Type

      ```
      resolve :: [Node] -> Party -> [String]
      ```
    */
    resolve =
      nodes: party:
      let
        given = lib.filterAttrs (_: value: value != null && value != false) party;
        field = lib.head (lib.attrNames given);
        value = given.${field};

        named =
          {
            node = lib.filter (node: node.name == value) nodes;
            role = lib.filter (node: lib.elem value node.tags) nodes;
            kind = lib.filter (node: node.kind == value) nodes;
          }
          .${field};
      in
      lib.throwIfNot (lib.length (lib.attrNames given) == 1)
        "vpn: a party is exactly one of node, role, kind or everyone, but found ${builtins.toJSON party}"
        (
          if field == "everyone" then
            [ "*" ]
          else
            lib.throwIf (named == [ ]) "vpn: nothing on the tailnet has the ${field} '${value}'" (
              lib.sort lib.lessThan (map tag named)
            )
        );

    /**
      The policy Headscale reads.

      # Inputs

      `nodes`
      : Everything on the tailnet, with the roles it holds.

      `grants`
      : Who reaches whom, and on which ports. All of them, without `ports`.

      `egress`
      : Who may leave for the internet through an exit node.

      # Type

      ```
      compile :: { nodes :: [Node], grants :: [Grant], egress :: [Party] } -> Policy
      ```
    */
    compile =
      {
        nodes,
        grants,
        egress,
      }:
      let
        exits = lib.sort lib.lessThan (
          map tag (lib.filter (node: lib.elem policy.vars.exit-node node.tags) nodes)
        );
      in
      {
        # Nobody owns a tag, so none can be asked for. A machine has the
        # one its key carries.
        tagOwners = lib.listToAttrs (map (node: lib.nameValuePair (tag node) [ ]) nodes);

        grants =
          map (grant: {
            src = resolve nodes grant.from;
            dst = resolve nodes grant.to;
            ip = if grant.ports == null then [ "*" ] else map toString grant.ports;
          }) grants
          ++ lib.optional (exits != [ ] && egress != [ ]) {
            src = lib.unique (lib.concatMap (resolve nodes) egress);
            dst = [ "autogroup:internet" ];
            via = exits;
            ip = [ "*" ];
          };
      }
      // lib.optionalAttrs (exits != [ ]) {
        # Offering the way out is approved for whoever holds the role,
        # without anyone approving it by hand.
        autoApprovers.exitNode = exits;
      };
  };
}
