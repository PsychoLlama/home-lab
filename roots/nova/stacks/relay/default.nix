# The lab's iroh relay, reachable from the internet. For my own apps and
# experiments: the public relays limit how much passes through them.
#
# The machine it is on needs an address and a MAC address to its name, so
# the gateway can send the relay's ports to it, and something to keep the
# relay's name in DNS.
{
  platform,
  self,
  define,
  ...
}:

let
  relay = self;
  inherit (platform) network services;
  inherit (platform.services) gateway;
in

{
  forward = define.component {
    uses = { inherit (network) address mac; };

    provides =
      { address, mac }:
      [
        (gateway.port-forward {
          inherit address mac;
          tcp = [ services.relay.vars.port ];
          udp = [ services.relay.vars.discovery-port ];
        })
      ];
  };

  unit = define.group {
    includes = [
      (services.relay.unit {
        subdomain = "iroh";
        token = ./token.age;

        # Cloudflare API token, for the zone's DNS, as
        # `CLOUDFLARE_DNS_API_TOKEN=…`. The relay's own: it proves the
        # name when the certificate is issued.
        # Create at: https://dash.cloudflare.com/profile/api-tokens
        # Permissions: Zone DNS Edit + Zone Read for selfhosted.city
        credentials = ./cloudflare-token.age;
      })

      relay.forward
    ];
  };
}
