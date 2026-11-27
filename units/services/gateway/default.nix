# A NAT gateway and firewall between the datacenter's networks and the
# internet.
{
  lib,
  rhizome,
  units,
  self,
  module,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) datacenter nixos;
in

{
  # Ports opened to the internet and sent to one address.
  port-forward = module.channel "port-forward" {
    level = datacenter.level;
    merge = rhizome.merge.list;
    optional = true;

    type = {
      address = t.str;
      tcp = t.default (t.list t.int) [ ];
      udp = t.default (t.list t.int) [ ];
    };
  };

  unit = module.component "unit" (cfg: {
    input = {
      # The interface facing the internet.
      wan = t.str;

      # The interface each network is routed on, by network name.
      interfaces = t.attrs-of t.str;
    };

    uses = {
      inherit (datacenter) networks;
      forwards = self.port-forward;
    };

    config =
      { networks, forwards }:
      let
        routed = lib.mapAttrs (
          name: interface:
          (networks.${name} or (throw "gateway: `${name}` is not a network in this datacenter"))
          // {
            inherit interface;
          }
        ) cfg.interfaces;
      in
      [
        (nixos.module {
          networking = {
            useDHCP = false;

            interfaces = lib.mkMerge [
              {
                # Get a public IP from the WAN link, presumably an ISP.
                ${cfg.wan}.useDHCP = lib.mkDefault true;
              }

              # Statically assign the gateway IP to all managed LAN interfaces.
              (lib.mapAttrs' (_: network: {
                name = network.interface;
                value = {
                  useDHCP = false;
                  ipv4.addresses = [
                    {
                      address = network.gateway;
                      prefixLength = network.subnet.prefix-length;
                    }
                  ];
                };
              }) routed)
            ];

            nat = {
              enable = true;
              externalInterface = cfg.wan;
              internalInterfaces = lib.mapAttrsToList (_: network: network.interface) routed;

              internalIPs = lib.mapAttrsToList (
                _: network: "${network.gateway}/${toString network.subnet.prefix-length}"
              ) routed;

              forwardPorts = lib.concatMap (
                forward:
                lib.concatLists (
                  lib.mapAttrsToList (
                    proto:
                    map (port: {
                      inherit proto;
                      sourcePort = port;
                      destination = "${forward.address}:${toString port}";
                    })
                  ) { inherit (forward) tcp udp; }
                )
              ) forwards;
            };

            firewall.interfaces =
              # Expose SSH to all LAN interfaces.
              lib.mapAttrs' (_: network: {
                name = network.interface;
                value.allowedTCPPorts = [ 22 ];
              }) routed
              // lib.optionalAttrs (forwards != [ ]) {
                ${cfg.wan} = {
                  allowedUDPPorts = lib.concatMap (forward: forward.udp) forwards;
                  allowedTCPPorts = lib.concatMap (forward: forward.tcp) forwards;
                };
              };
          };

          # SSH should not be accessible from the open internet.
          services.openssh.openFirewall = lib.mkDefault false;

          # Enable strict reverse path filtering. This guards against some forms of
          # IP spoofing.
          boot.kernel.sysctl = lib.mkMerge [
            {
              # Enable for the WAN interface.
              "net.ipv4.conf.default.rp_filter" = lib.mkDefault 1;
              "net.ipv4.conf.${cfg.wan}.rp_filter" = lib.mkDefault 1;
            }

            # Enable for all LAN interfaces.
            (lib.mapAttrs' (_: network: {
              name = "net.ipv4.conf.${network.interface}.rp_filter";
              value = lib.mkDefault 1;
            }) routed)
          ];
        })
      ];
  });
}
