# Wi-Fi: the UniFi Network Controller, which manages UniFi access points,
# and the MongoDB it keeps what it knows in.
#
# Both are containers. Neither is in the binary cache, and MongoDB would
# take a small machine hours to compile. The database only runs on
# ARMv8.2 or newer: not on a Raspberry Pi 4.
#
# What the controller knows of its access points and their clients is
# only in its web UI. `metrics` serves it to monitoring too: UnPoller,
# which asks the controller whenever it is scraped.
{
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
  inherit (root)
    datacenter
    metrics
    network
    pkgs
    secrets
    ;
  inherit (host) nixos;
  inherit (root.services) vpn;
  inherit (wifi.vars) port ports secret;
  inherit (wifi.vars.poller) user;

  # Where the controller and its database keep everything, in a `config`
  # and a `db` that are already there.
  data-dir = t.str;
in

{
  vars = {
    # Where the web UI listens.
    port = 8443;

    # What the access points talk to.
    ports = {
      # Where they report, and are told what to be. UniFi allows no other
      # port.
      inform = 8080;

      # Lets the controller reach back to one.
      stun = 3478;
    };

    # The name the database's passwords are decrypted under.
    secret = "unifi-database";

    poller = {
      # Where UnPoller serves metrics.
      port = 9130;

      # The account it reads the controller with, and the name its
      # password is decrypted under.
      user = "unpoller";
      secret = "unifi-poller";
    };

    # The systemd units that need the data directory, for whoever must
    # hold them back until it is there.
    systemd.services = [
      "podman-unifi"
      "podman-unifi-db"
    ];
  };

  controller = define.component (input: {
    type = { inherit data-dir; };

    uses = {
      inherit (datacenter) timezone;
      inherit (network) interface;
      inherit (pkgs) custom;
    };

    provides =
      {
        timezone,
        interface,
        custom,
      }:
      let
        # Pinned by digest: see `pkgs/`. Loaded from the Nix store, and
        # never fetched when a container starts.
        pinned = image: {
          image = "docker.io/${image.imageName}:${image.imageTag}";
          imageFile = image;
          pull = "never";
        };

        # What both are told of the database: the controller to log in,
        # MongoDB to make the user it logs in as.
        database = {
          MONGO_USER = "unifi";
          MONGO_DBNAME = "unifi";
          MONGO_AUTHSOURCE = "admin";
        };
      in
      [
        (nixos.module (
          { config, ... }:

          {
            virtualisation.oci-containers.backend = "podman";

            # The controller finds the database by its container's name.
            virtualisation.podman.defaultNetwork.settings.dns_enabled = true;

            virtualisation.oci-containers.containers = {
              unifi-db = pinned custom.mongodb-image // {
                # Half the machine's memory, left to itself. This is the
                # least it accepts, and a few access points need no more.
                cmd = [
                  "--wiredTigerCacheSizeGB"
                  "0.25"
                ];

                environment = database // {
                  MONGO_INITDB_ROOT_USERNAME = "root";
                };

                environmentFiles = [ config.age.secrets.${secret}.path ];

                volumes = [
                  "${input.data-dir}/db:/data/db"

                  # Makes the controller's user, the first time it starts.
                  "${./init-mongo.sh}:/docker-entrypoint-initdb.d/init-mongo.sh:ro"
                ];
              };

              unifi = pinned custom.unifi-image // {
                dependsOn = [ "unifi-db" ];

                environment = database // {
                  TZ = timezone;
                  MONGO_HOST = "unifi-db";
                  MONGO_PORT = "27017";

                  # Container has no IPv6 route; force IPv4 so SSO calls reach sso.ui.com.
                  JAVA_TOOL_OPTIONS = "-Djava.net.preferIPv4Stack=true";
                };

                environmentFiles = [ config.age.secrets.${secret}.path ];

                # On every interface, as far as Podman is concerned. The
                # table below says which.
                ports = [
                  "${toString ports.inform}:8080"
                  "${toString ports.stun}:3478/udp"
                  "${toString port}:8443"
                ];

                volumes = [
                  "${input.data-dir}/config:/config"
                ];
              };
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
            # So nothing reaches a container but what is named here:
            # access points from the machine's network, and the web UI
            # from the tailnet, where the proxy is. The firewall's own
            # rules come too late: this runs ahead of them.
            networking.nftables.tables.wifi = {
              family = "inet";

              content = ''
                chain forward {
                  type filter hook forward priority filter - 1; policy accept;
                  oifname != "podman0" accept
                  iifname "podman0" accept comment "between containers"
                  ct state established,related accept
                  iifname "${interface}" tcp dport ${toString ports.inform} accept comment "inform"
                  iifname "${interface}" udp dport ${toString ports.stun} accept comment "STUN"
                  iifname "${vpn.vars.interface}" tcp dport ${toString port} accept comment "web UI"
                  drop
                }
              '';
            };
          }
        ))
      ];
  });

  # Serves what the controller knows as metrics, on the machine it runs on.
  #
  # The controller has no way to declare an account. Make this one by
  # hand, under Admins: named as `vars.poller.user`, restricted to local
  # access, and view only.
  metrics = define.group (input: {
    type = {
      # The account's password, as an encrypted file holding only that.
      password = t.path;
    };

    includes = [
      (secrets.use {
        name = wifi.vars.poller.secret;
        file = input.password;
        owner = "unpoller-exporter";
      })

      wifi.poller
    ];
  });

  poller = define.component {
    uses = { inherit (host) name; };

    provides =
      { name }:
      [
        (metrics.scrape {
          job = "unifi";
          host = name;
          inherit (wifi.vars.poller) port;

          # Every scrape asks the controller, which hears from an access
          # point no more often than this.
          interval = "30s";
        })

        (nixos.module (
          { config, ... }:

          {
            services.prometheus.exporters.unpoller = {
              enable = true;
              inherit (wifi.vars.poller) port;

              # Whoever scrapes it is on this machine.
              listenAddress = "127.0.0.1";

              # It would say so each time it is scraped.
              log.quiet = true;

              controllers = [
                {
                  inherit user;
                  pass = config.age.secrets.${wifi.vars.poller.secret}.path;
                  url = "https://127.0.0.1:${toString port}";

                  # The controller signs its own certificate.
                  verify_ssl = false;
                }
              ];
            };
          }
        ))
      ];
  };

  unit = define.group (input: {
    type = {
      inherit data-dir;

      # The database's passwords, as an encrypted file of two lines:
      # `MONGO_INITDB_ROOT_PASSWORD=` and `MONGO_PASS=`. Letters and
      # digits only: the controller pastes its own into a URL.
      # Generate each with: `openssl rand -hex 24`
      database = t.path;
    };

    includes = [
      (secrets.use {
        name = secret;
        file = input.database;
      })

      (wifi.controller { inherit (input) data-dir; })
    ];
  });
}
