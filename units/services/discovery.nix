# Service discovery: an etcd server holding DNS records, written by
# whoever learns about a host and served by the DNS server.
{
  lib,
  rhizome,
  units,
  self,
  define,
  ...
}:

let
  t = rhizome.types;
  inherit (units.platform) datacenter host nixos;
in

{
  # Where etcd listens for clients.
  values.port = 2379;

  # A DNS name for something that can't announce its own.
  host-record = define.fact (
    { many, as, ... }: {
      scope = datacenter.scope;
      holds = many as.list;
      allow-unread = true;

      type = {
        name = t.str;
        address = t.str;
      };
    }
  );

  # Where host records are kept, for whoever writes them or serves them.
  # Null when the datacenter has no discovery server.
  registry = define.fact (
    { one, ... }: {
      scope = datacenter.scope;
      holds = one.with-default null;
      allow-unread = true;

      type = t.either t.null (
        t.from {
          # The DNS zone hosts appear under: `host.nova.example.com`.
          zone = t.str;

          # The etcd path all DNS records live under: `/dns`.
          path = t.str;

          # The etcd key prefix for this zone: `/dns/com/example/nova/host`.
          prefix = t.str;
        }
      );
    }
  );

  unit = define.unit (input: {
    type = {
      # Non-firewalled network interfaces allowed to reach etcd.
      interfaces = t.default (t.list t.str) [ ];

      # The etcd key all DNS records live under.
      path = t.default t.str "dns";
    };

    uses = {
      inherit (datacenter) zone;
      inherit (host) name address;
      records = self.host-record;
    };

    provides =
      {
        zone,
        name,
        address,
        records,
      }:
      let
        hosts = "host.${zone.datacenter}.${zone.domain}";

        # "host.nova.example.com" under "dns" is "/dns/com/example/nova/host".
        prefix =
          "/" + lib.concatStringsSep "/" (lib.reverseList (lib.splitString "." "${hosts}.${input.path}"));

        # This machine first, then whatever asked for a name.
        static = [ { inherit name address; } ] ++ records;
      in
      [
        (self.registry {
          zone = hosts;
          path = "/${input.path}";
          inherit prefix;
        })

        # TODO: Add a client service daemon that performs healthchecks and
        # updates etcd.
        (nixos.module (
          { config, pkgs, ... }:

          let
            json = pkgs.formats.json { };
          in

          {
            services.etcd = {
              enable = true;
              package = pkgs.etcd;
              extraConf = {
                # Bind to all interfaces. Highly discouraged, but it's my LAN.
                LISTEN_CLIENT_URLS = "http://0.0.0.0:${toString self.values.port}";
              };
            };

            # Add static records as soon as the service is ready. Old ones are
            # not removed. They must be purged manually.
            systemd.services.etcd.postStart = lib.concatMapStringsSep "\n" (
              record:
              let
                file = json.generate "${if record.name == name then "host" else record.name}-record.json" {
                  host = record.address;
                  type = "A";
                };
              in
              ''
                ${config.services.etcd.package}/bin/etcdctl put -- ${prefix}/${record.name} < ${file}
              ''
            ) static;

            # Open the firewall for etcd.
            networking.firewall.interfaces = lib.genAttrs input.interfaces (_: {
              allowedTCPPorts = [ self.values.port ];
            });
          }
        ))
      ];
  });
}
