# Keeps the public names of the machine it is on pointed at it. Whatever
# else is on the machine says which names those are.
{ platform, define, ... }:

let
  inherit (platform.services) dynamic-dns;
in

{
  unit = define.group {
    includes = [
      # Cloudflare API token, for the zone's DNS, as `CLOUDFLARE_API_TOKEN=…`.
      # Create at: https://dash.cloudflare.com/profile/api-tokens
      # Permissions: Zone DNS Edit + Zone Read for selfhosted.city
      (dynamic-dns.unit { credentials = ./cloudflare-token.age; })
    ];
  };
}
