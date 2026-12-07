# TLS certificates, for what terminates TLS itself. Whoever needs one asks,
# and it is issued by Let's Encrypt and renewed before it runs out.
#
# The name is proven over DNS, at Cloudflare. Nothing has to be reachable
# to get a certificate, on port 443 or any other. The reverse proxy keeps
# its own certificates, and asks for nothing here.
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
  certificate = self;
  inherit (root) secrets;
  inherit (host) nixos;
  inherit (certificate.vars) directory group secret;
in

{
  vars = {
    # Where certificates are kept, each in a directory of its name.
    directory = "/var/lib/acme";

    # Who may read them. A service joins it to read its own.
    group = "acme";

    # The name the credentials are decrypted under.
    secret = "certificate-credentials";
  };

  /**
    Where the certificate asked for under `name` is kept: the full chain,
    and its private key.

    # Type

    ```
    files :: String -> { chain :: String, key :: String }
    ```
  */
  lib.files = name: {
    chain = "${directory}/${name}/fullchain.pem";
    key = "${directory}/${name}/key.pem";
  };

  # A certificate this machine should hold.
  request = define.collection {
    scope = host.scope;

    type = {
      # What it is kept under: see `lib.files`.
      name = t.str;

      # The name it is for.
      domain = t.str;

      # Systemd units restarted when it is renewed. They read it once.
      restart = t.default (t.list t.str) [ ];
    };
  };

  main = define.component {
    uses.requests = certificate.request;

    provides =
      { requests }:
      [
        (nixos.module (
          { config, ... }:
          {
            security.acme = {
              # Let's Encrypt's subscriber agreement.
              acceptTerms = true;

              defaults = {
                inherit group;

                # P-384 keys. No issuer signs for a post-quantum key yet,
                # and this is the strongest it does sign for.
                keyType = "ec384";
                dnsProvider = "cloudflare";
                environmentFile = config.age.secrets.${secret}.path;

                # Asked whether the challenge is visible yet. The lab's
                # own resolver answers some of these names differently
                # than the world sees them.
                dnsResolver = "1.1.1.1:53";
              };

              certs = lib.listToAttrs (
                map (
                  request:
                  lib.nameValuePair request.name {
                    inherit (request) domain;
                    reloadServices = request.restart;
                  }
                ) requests
              );
            };
          }
        ))
      ];
  };

  unit = define.group (input: {
    # An API token allowed to edit the zone's DNS, as
    # `CLOUDFLARE_DNS_API_TOKEN=…`: the encrypted file.
    type.credentials = t.path;

    includes = [
      certificate.main

      (secrets.use {
        name = secret;
        file = input.credentials;
      })
    ];
  });
}
