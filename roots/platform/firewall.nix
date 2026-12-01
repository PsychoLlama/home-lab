# What a machine lets in. Whoever listens says on which port and
# interfaces, and nothing else is opened.
{
  lib,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  firewall = self;
  inherit (root) host nixos;
in

{
  # A TCP port this machine accepts connections on.
  tcp = define.collection {
    scope = host.scope;

    type = {
      port = t.int;

      # The interfaces it is opened on. Left out, it is all of them.
      interfaces = t.optional (t.list t.str);
    };
  };

  # A UDP port this machine accepts packets on.
  udp = define.collection {
    scope = host.scope;
    type = firewall.tcp.type;
  };

  # Opens what the machine's units asked for.
  unit = define.component {
    uses = { inherit (firewall) tcp udp; };

    provides =
      { tcp, udp }:
      [
        (nixos.module {
          networking.firewall = lib.mkMerge (
            lib.concatLists (
              lib.mapAttrsToList
                (
                  option:
                  map (
                    { port, interfaces }:
                    if interfaces == null then
                      { ${option} = [ port ]; }
                    else
                      {
                        interfaces = lib.genAttrs interfaces (_: {
                          ${option} = [ port ];
                        });
                      }
                  )
                )
                {
                  allowedTCPPorts = tcp;
                  allowedUDPPorts = udp;
                }
            )
          );
        })
      ];
  };
}
