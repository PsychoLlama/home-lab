# Wi-Fi: the UniFi Network Controller, which manages UniFi access points.
{
  lib,
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  wifi = self;
  inherit (root) datacenter firewall;
  inherit (host) nixos;
  inherit (wifi.vars) image port;
in

{
  vars = {
    # Where the web UI listens.
    port = 8443;

    # The controller's image, pinned by digest: a system is the same
    # wherever and whenever it is built, and rolling one back brings its
    # image back with it. `just update` moves the pin.
    #
    # The hash is of the arm64 image. Another architecture fails to build
    # rather than run something that was never pinned.
    image = lib.importJSON ./image.json;
  };

  unit = define.component (input: {
    type = {
      # The network the access points are on, and the interface it is
      # reached by. Nothing is exposed anywhere else.
      network = t.str;
      interface = t.str;

      # This machine's Tailscale address, for the web UI.
      # TODO: Hardcoded IP is brittle - if the Tailscale IP changes, this
      # breaks.
      tailscale-address = t.str;
    };

    uses = { inherit (datacenter) networks timezone; };

    provides =
      { networks, timezone }:
      let
        address = networks.${input.network}.gateway;
      in
      [
        # Only what the access points need. The web UI is reached through
        # Tailscale ingress.
        (firewall.tcp {
          port = 8080; # Device inform
          interfaces = [ input.interface ];
        })

        (firewall.udp.each [
          {
            port = 3478; # STUN
            interfaces = [ input.interface ];
          }
          {
            port = 10001; # Discovery
            interfaces = [ input.interface ];
          }
        ])

        (nixos.module (
          { pkgs, ... }:
          {
            # Using a container because I don't want to compile MongoDB from source.
            # The packages aren't in hydra.
            virtualisation.oci-containers.backend = "podman";
            virtualisation.oci-containers.containers.unifi = {
              # Loaded from the Nix store, and never fetched when it starts.
              image = "docker.io/${image.finalImageName}:${image.finalImageTag}";
              imageFile = pkgs.dockerTools.pullImage image;
              pull = "never";
              environment = {
                TZ = timezone;
                # Container has no IPv6 route; force IPv4 so SSO calls reach sso.ui.com.
                JVM_EXTRA_OPTS = "-Djava.net.preferIPv4Stack=true";
              };
              # Bind to specific interfaces - not exposed to WAN
              ports = [
                # Device inform: APs phone home to report status and receive config
                "${address}:8080:8080"

                # STUN: NAT traversal for guest portal hotspot functionality
                "${address}:3478:3478/udp"

                # AP discovery: L3 adoption when APs aren't on the same L2 network
                "${address}:10001:10001/udp"

                # Web UI: HTTPS management interface, exposed only on Tailscale IP
                # so ingress can proxy it.
                "${input.tailscale-address}:${toString port}:8443"
              ];
              volumes = [
                "unifi-data:/unifi"
              ];
            };

            networking.nftables.enable = true;

            # Podman keeps its rules in a table of its own. Reloading the
            # firewall must leave it be, and a machine with an old
            # `stateVersion` defaults to flushing everything.
            networking.nftables.flushRuleset = false;

            # A gateway that filters what it forwards would otherwise drop
            # what the container sends out.
            networking.firewall.extraForwardRules = ''
              iifname "podman0" accept comment "from containers"
            '';

            # Podman publishes a port by rewriting where it goes, and the
            # firewall lets through whatever was rewritten, from anywhere.
            # So what is published at the network's address is dropped
            # unless it arrived from that network. The firewall's own
            # rules come too late: this runs ahead of them.
            networking.nftables.tables.wifi = {
              family = "inet";

              content = ''
                chain forward {
                  type filter hook forward priority filter - 1; policy accept;
                  ct direction original ct original ip daddr ${address} iifname != "${input.interface}" drop comment "access points only"
                }
              '';
            };
          }
        ))
      ];
  });
}
