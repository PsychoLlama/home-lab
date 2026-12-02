# Dynamic DNS, kept at Cloudflare: points a machine's public names at
# wherever the internet finds it today.
#
# The two families find it differently. IPv4 is translated, so every
# machine is found at the one address the ISP leases the datacenter, and
# the gateway decides who gets what arrives there. IPv6 is routed, so a
# machine is found at its own address. A name is therefore kept by the
# machine it leads to: no other can tell what its address is.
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
  dynamic-dns = self;
  inherit (root) secrets;
  inherit (host) nixos;
  inherit (dynamic-dns.vars) secret;
in

{
  # The name the credentials are decrypted under.
  vars.secret = "cloudflare-ddns";

  # A public name that leads to this machine.
  name = define.collection {
    scope = host.scope;
    type = t.str;
  };

  main = define.component {
    uses.names = dynamic-dns.name;

    provides =
      { names }:
      [
        (nixos.module (
          { config, ... }:
          {
            services.cloudflare-ddns = {
              enable = true;
              credentialsFile = config.age.secrets.${secret}.path;

              # Each family's address is asked of Cloudflare over that
              # family, which sees where the question came from.
              domains = lib.unique names;
            };
          }
        ))
      ];
  };

  unit = define.group (input: {
    # An API token allowed to edit the zone's DNS, as
    # `CLOUDFLARE_API_TOKEN=…`: the encrypted file.
    type.credentials = t.path;

    includes = [
      dynamic-dns.main

      (secrets.use {
        name = secret;
        file = input.credentials;
      })
    ];
  });
}
