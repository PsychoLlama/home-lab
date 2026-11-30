# Dynamic DNS, kept at Cloudflare: points every public name at wherever
# the internet finds this datacenter today.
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
  cloudflare-ddns = self;
  inherit (root) ingress nixos secrets;
  inherit (cloudflare-ddns.values) secret;
in

{
  # The name the credentials are decrypted under.
  values.secret = "cloudflare-ddns";

  main = define.unit {
    uses.routes = ingress.public;

    provides =
      { routes }:
      [
        (nixos.module (
          { config, ... }:
          {
            services.cloudflare-ddns = {
              enable = true;
              credentialsFile = config.age.secrets.${secret}.path;
              domains = lib.unique (map (route: route.name) routes);

              # The address is asked of Cloudflare, which sees the one the
              # ISP leased whoever is behind it. Over IPv6 it would see
              # this machine's own, and nothing has decided that is where
              # public names should lead.
              provider.ipv6 = "none";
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
      cloudflare-ddns.main

      (secrets.use {
        name = secret;
        file = input.credentials;
      })
    ];
  });
}
