# The warehouse: PostgreSQL, holding a copy of what the datacenter keeps
# for good, shaped for asking questions of it. The files stay the record.
# Nothing is only here: empty it and it is loaded again.
#
# It listens on a socket and nowhere on the network. A user on its machine
# is let in under their own name, if the warehouse has a role by that
# name, and only reads.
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
  warehouse = self;
  inherit (root) metrics python test;
  inherit (host) nixos;
  inherit (root.services) host-metrics monitoring;
  inherit (warehouse.vars) database socket user;
in

{
  vars = {
    # The database, for whoever asks it.
    database = "warehouse";

    # Who loads it, and owns what is loaded: a user of the machine and a
    # role of the same name. PostgreSQL gives a role the database it is
    # named for.
    user = database;

    # The directory of the socket it listens on.
    socket = "/run/postgresql";

    # What needs the database's directory, for whoever must hold them
    # back until it is there.
    systemd = {
      services = [ "postgresql" ];
      targets = [ "postgresql" ];
    };
  };

  # Keeps the database, and lets in who may read it.
  store = define.component (input: {
    type = {
      # Where the database is kept. It belongs to `postgres`, and is
      # empty until the first start.
      data-dir = t.str;

      # The users of this machine who may read: `grafana`.
      readers = t.list t.str;
    };

    provides = [
      (test.vm ./vm.test.nix)

      (nixos.module (
        { pkgs, ... }:

        {
          users = {
            groups.${user} = { };

            users.${user} = {
              isSystemUser = true;
              group = user;
            };
          };

          services.postgresql = {
            enable = true;
            dataDir = input.data-dir;

            # Named, where the default follows the release: a newer one
            # can't read an older one's directory. To move to it, empty
            # the directory and load everything again.
            package = pkgs.postgresql_18;

            ensureDatabases = [ database ];

            ensureUsers = [
              {
                name = user;
                ensureDBOwnership = true;
              }
            ]
            ++ map (name: { inherit name; }) input.readers;

            # Over the socket, as the user they are on this machine. The
            # module would also take passwords from this machine's
            # network.
            authentication = lib.mkForce ''
              local all         postgres peer map=postgres
              local ${database} all      peer
            '';

            settings = {
              # The socket only.
              listen_addresses = lib.mkForce "";

              # It is asked something every few days, and shares these
              # machines: a quarter of the default, and a fifth of the
              # connections.
              shared_buffers = "32MB";
              max_connections = 20;
            };
          };
        }
      ))
    ];
  });

  # Loads the metrics kept for good: each hour of each series, as
  # `metrics.hourly`. See `_metrics/load.py`.
  metrics = define.component (input: {
    type = {
      # Where `monitoring.archive` keeps its files.
      dir = t.str;
    };

    uses = { inherit (python) script; };

    provides =
      { script }:
      let
        # What writes the archive. A load follows each time it does.
        archive = map (unit: "${unit}.service") monitoring.vars.archive.systemd.services;
      in
      [
        # A load a day, so two were missed. A load that fails says so
        # itself: this is for one that never ran.
        (metrics.alert {
          name = "warehouse-behind";
          expr = "time() - warehouse_metrics_loaded_timestamp_seconds > 36 * 3600";
          summary = "the warehouse on {{ $labels.instance }} last took in the metrics archive {{ $value | humanizeDuration }} ago";
        })

        (nixos.module (
          { config, pkgs, ... }:

          {
            systemd.services.warehouse-metrics = {
              description = "Warehouse load of the metrics archive";

              # After the archive is written, and whenever the warehouse
              # starts: it may have been away for a while.
              requires = [ "postgresql.target" ];
              after = [ "postgresql.target" ] ++ archive;
              wantedBy = [ "postgresql.target" ] ++ archive;

              path = [ config.services.postgresql.finalPackage ];

              environment = {
                ARCHIVE_DIR = input.dir;
                WAREHOUSE_SQL = "${./_metrics}";

                PGHOST = socket;
                PGDATABASE = database;

                # A file is a day as UTC counts it.
                PGTZ = "UTC";
              };

              serviceConfig = {
                Type = "oneshot";
                User = user;
                ExecStart = script "warehouse-metrics" { } ./_metrics/load.py;

                # When it last succeeded, served with the machine's
                # metrics. As root, who owns the directory. The file is
                # moved in whole: the exporter reads it whenever it is
                # asked.
                ExecStartPost = "+${pkgs.writeShellScript "warehouse-metrics-loaded" ''
                  mkdir --parents ${host-metrics.vars.textfiles}
                  cd ${host-metrics.vars.textfiles}

                  echo "warehouse_metrics_loaded_timestamp_seconds $(date +%s)" > warehouse-metrics.partial
                  mv warehouse-metrics.partial warehouse-metrics.prom
                ''}";

                ProtectSystem = "strict";
                ProtectHome = true;
                PrivateTmp = true;
              };
            };
          }
        ))
      ];
  });
}
