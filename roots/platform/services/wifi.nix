# Wi-Fi: the UniFi Network Controller, which manages UniFi access points.
{
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  wifi = self;
  inherit (root) datacenter nixos;
  inherit (wifi.vars) port;
in

{
  # Where the web UI listens.
  vars.port = 8443;

  unit = define.unit (input: {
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

    uses = { inherit (datacenter) networks; };

    provides =
      { networks }:
      let
        address = networks.${input.network}.gateway;
      in
      [
        (nixos.module {
          # Using a container because I don't want to compile MongoDB from source.
          # The packages aren't in hydra.
          virtualisation.oci-containers.backend = "podman";
          virtualisation.oci-containers.containers.unifi = {
            image = "jacobalberty/unifi:latest";
            environment = {
              TZ = "America/New_York";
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

          # A gateway that filters what it forwards would otherwise drop
          # what the container sends out.
          networking.firewall.extraForwardRules = ''
            iifname "podman0" accept comment "from containers"
          '';

          # Only open ports needed for AP communication (not web UI - use Tailscale ingress)
          networking.firewall.interfaces.${input.interface} = {
            allowedTCPPorts = [ 8080 ]; # Device inform
            allowedUDPPorts = [
              3478
              10001
            ]; # STUN + discovery
          };
        })
      ];
  });
}
