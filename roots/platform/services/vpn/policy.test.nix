{ root, ... }:

let
  inherit (root.services.vpn.policy.lib) compile resolve;

  nodes = [
    {
      name = "web";
      kind = "host";
      tags = [ "ingress" ];
    }
    {
      name = "nas";
      kind = "host";
      tags = [
        "storage"
        "exit-node"
      ];
    }
    {
      name = "laptop";
      kind = "device";
      tags = [ ];
    }
  ];

  party =
    given:
    {
      node = null;
      role = null;
      kind = null;
      everyone = false;
    }
    // given;

  succeeds = expr: (builtins.tryEval (builtins.deepSeq expr expr)).success;
in

{
  # A role never reaches the tailnet: it becomes whoever holds it.
  testRolesBecomeIdentities = {
    expr = compile {
      inherit nodes;
      egress = [ (party { node = "laptop"; }) ];

      grants = [
        {
          from = party { role = "ingress"; };
          to = party { node = "nas"; };
          ports = [
            8080
            9090
          ];
        }
        {
          from = party { kind = "device"; };
          to = party { everyone = true; };
          ports = null;
        }
        {
          from = party { everyone = true; };
          to = party { kind = "host"; };
          ports = [ 53 ];
        }
      ];
    };

    expected = {
      tagOwners = {
        "tag:host.web" = [ ];
        "tag:host.nas" = [ ];
        "tag:device.laptop" = [ ];
      };

      grants = [
        {
          src = [ "tag:host.web" ];
          dst = [ "tag:host.nas" ];
          ip = [
            "8080"
            "9090"
          ];
        }
        {
          src = [ "tag:device.laptop" ];
          dst = [ "*" ];
          ip = [ "*" ];
        }
        {
          src = [ "*" ];
          dst = [
            "tag:host.nas"
            "tag:host.web"
          ];
          ip = [ "53" ];
        }
        {
          src = [ "tag:device.laptop" ];
          dst = [ "autogroup:internet" ];
          via = [ "tag:host.nas" ];
          ip = [ "*" ];
        }
      ];

      autoApprovers.exitNode = [ "tag:host.nas" ];
    };
  };

  # With no way out, nobody is offered one and nothing is approved.
  testNoExitNode = {
    expr = compile {
      nodes = [ (builtins.head nodes) ];
      grants = [ ];
      egress = [ (party { node = "web"; }) ];
    };

    expected = {
      tagOwners."tag:host.web" = [ ];
      grants = [ ];
    };
  };

  # A party naming nobody is a typo, not a grant of nothing.
  testNobodyIsRefused = {
    expr = map (given: succeeds (resolve nodes (party given))) [
      { role = "ingres"; }
      { node = "nas-001"; }
      { kind = "hosts"; }
      { }
      {
        node = "nas";
        role = "storage";
      }
    ];

    expected = [
      false
      false
      false
      false
      false
    ];
  };
}
