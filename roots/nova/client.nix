# What a machine outside the lab is told about it: one that administers
# it, or sends it telemetry. Another flake reads this from the lab's
# evaluation, and none of the lab's own configuration.
{
  lib,
  host,
  platform,
  types,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  client = self;
  inherit (platform) datacenter;
  inherit (root.hosts.vars) keys;
  inherit (platform.services)
    backup
    ingest
    logs
    monitoring
    traces
    vpn
    ;
in

{
  # The SSH host keys a machine is known by.
  vars.host-keys = t.list t.str;

  # One of the lab's machines, and the SSH host keys it is known by.
  host = define.collection {
    scope = datacenter.scope;

    type = {
      name = host.name.type;
      keys = client.vars.host-keys;
    };
  };

  # Reaches the root, and is read from outside it.
  lab = define.fact {
    allow-unread = true;

    type = {
      # The DNS domain machines and devices are named under.
      host-domain = t.str;

      # Each machine's SSH host keys, by its name.
      hosts = t.attrs-of client.vars.host-keys;

      # The age recipient of whoever runs the lab, who decrypts its secrets.
      admin = t.str;

      # Where backups are sent: a restic REST server.
      backups = backup.url.type;

      # Where the tailnet's server is reached, for whoever joins.
      vpn = vpn.server.url.type;

      # Where OpenTelemetry is sent, a URL for each kind.
      otlp = {
        metrics = t.str;
        logs = t.str;
        traces = t.str;
      };
    };
  };

  unit = define.component {
    uses = {
      inherit (datacenter) host-domain;
      inherit (ingest) server;
      inherit (vpn.server) url;
      backups = backup.url;
      hosts = client.host;
    };

    provides =
      {
        host-domain,
        server,
        url,
        backups,
        hosts,
      }:
      let
        ingest = lib.throwIf (
          server == null
        ) "client: nothing takes in the lab's telemetry" "http://${server.host}:${toString server.port}";
      in
      [
        (client.lab {
          inherit host-domain backups;
          admin = keys.secrets;
          vpn = url;
          hosts = lib.listToAttrs (map (machine: lib.nameValuePair machine.name machine.keys) hosts);

          otlp = {
            metrics = "${ingest}${monitoring.vars.otlp}";
            logs = "${ingest}${logs.vars.otlp}";
            traces = "${ingest}${traces.vars.otlp}";
          };
        })
      ];
  };
}
