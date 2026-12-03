# The tailnet's coordination server: Headscale. It tells every machine
# who else is on the tailnet and what each may reach, and relays for two
# that cannot reach each other directly.
#
# It holds identity and nothing else: which key a machine joined with, and
# the address it was given. Who reaches whom is a file written here, and
# Headscale refuses to change it any other way.
#
# It is served from behind the proxy, under a public name. The proxy
# reaches it over loopback: nothing on the way to it may need the tailnet.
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
  vpn.server = self;
  inherit (root)
    datacenter
    firewall
    ingress
    metrics
    network
    test
    ;
  inherit (host) nixos;
  inherit (root.services) dns host-metrics logs;
  inherit (root.services.vpn) node policy;

  inherit (vpn.server.vars)
    port
    metrics-port
    relay-port
    input-type
    ;
in

{
  vars = {
    # Where the proxy finds it, on this machine alone.
    port = 8087;

    metrics-port = 9097;

    # STUN, which machines ask to learn how the internet sees them.
    relay-port = 3478;

    input-type = {
      # The name it is reached under, inside the datacenter's domain.
      subdomain = t.str;

      # The tailnet address of whatever answers for the lab's names.
      resolver = t.str;
    };
  };

  # Where the server is reached, for whoever joins.
  url = define.fact {
    scope = datacenter.scope;
    type = t.str;
  };

  # A way through the tailnet. Nothing reaches anything without one.
  grant = define.collection {
    scope = datacenter.scope;

    type = {
      from = policy.vars.party;
      to = policy.vars.party;

      # Every port, left out.
      ports = t.optional (t.list t.int);
    };
  };

  # Who may leave for the internet through a machine that offers the way.
  egress = define.collection {
    scope = datacenter.scope;
    type = policy.vars.party;
  };

  # What the server asks of the rest of the lab. Kept apart from `main`,
  # which reads the names the lab answers for: a record stated there
  # would be one of them.
  offers = define.component (input: {
    type = { inherit (input-type) subdomain; };

    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      inherit (network) address;
    };

    provides =
      {
        zone,
        name,
        address,
      }:
      [
        (vpn.server.url "https://${input.subdomain}.${zone.domain}")

        # Only what a machine asks of it: its key, the control connection
        # and the relay. The rest is for registering by hand, and for an
        # API nothing here uses: pages and endpoints the internet has no
        # business finding. Nor `/bootstrap-dns`, which answers with the
        # name as this machine resolves it: its address in the datacenter.
        (ingress.public {
          name = "${input.subdomain}.${zone.domain}";
          path = "/key|/ts2021|/derp(/probe|/latency-check)?";
          backend = {
            host = name;
            inherit port;
          };
        })

        # From inside, the name leads straight to the machine. The public
        # answer is the house's own address, which IPv4 cannot reach from
        # within, and needs the internet to be learned at all.
        (dns.record {
          zone = zone.domain;
          type = "A";
          name = input.subdomain;
          value = address;
          lan-only = true;
        })
      ];
  });

  main = define.component (input: {
    type = { inherit (input-type) resolver; };

    uses = {
      inherit (datacenter) zone;
      inherit (host) name;
      inherit (dns) authority;
      inherit (vpn.server) url;
      nodes = node;
      grants = vpn.server.grant;
      egress = vpn.server.egress;
    };

    provides =
      {
        zone,
        name,
        authority,
        url,
        nodes,
        grants,
        egress,
      }:
      [
        (test.vm ./vm.test.nix)

        (metrics.scrape {
          job = "headscale";
          host = name;
          port = metrics-port;
        })

        (firewall.udp { port = relay-port; })

        # Nothing joins without a key, and a key is good for as long as
        # the lab is. One being used to make a machine the tailnet had
        # not seen is worth hearing about, whoever it was. A machine
        # coming back after a while away is the one it already was, and
        # is not.
        #
        # It is said once: the alert is over before whatever else joined
        # that hour can change the group and have it all said again.
        (metrics.alert {
          name = "vpn-joined";
          expr = "time() - vpn_node_created_timestamp_seconds < 600";
          "for" = "0m";
          summary = "{{ $labels.name }} joined the tailnet as {{ $labels.tag }}";
          event = true;
        })

        # Headscale writes JSON. A request says who made it and how it
        # was answered, and what happens to a machine names it.
        (logs.parse {
          unit = "headscale.service";
          format = "json";

          fields = {
            level = "level";
            "http.method" = "method";
            "http.uri" = "path";
            "http.client" = "remote";
            "http.status" = "status";
            "vpn.node" = "\"node.name\"";
            "vpn.event" = "message";
          };
        })

        (nixos.module (
          { config, pkgs, ... }:
          let
            # What the database must agree with.
            expected = (pkgs.formats.json { }).generate "tailnet.json" {
              tags = map policy.lib.tag nodes;

              exits = map policy.lib.tag (lib.filter (node: lib.elem policy.vars.exit-node node.tags) nodes);

              resolver = {
                tag = policy.lib.tag {
                  kind = "host";
                  name = authority.host;
                };

                address = input.resolver;
              };
            };

            audit = pkgs.writeShellApplication {
              name = "vpn-audit";

              runtimeInputs = [
                config.services.headscale.package
                pkgs.jq
              ];

              # What it found is served with the machine's metrics
              # either way: who is on the tailnet, and what is wrong.
              text = ''
                nodes=$(headscale nodes list --output json)
                metrics=${host-metrics.vars.textfiles}/vpn-audit.prom

                jq -L ${./jq} --raw-output --slurpfile expected ${expected} \
                  --from-file ${./jq}/metrics.jq <<< "$nodes" > "$metrics.next"

                mv "$metrics.next" "$metrics"

                findings=$(jq -L ${./jq} --raw-output --slurpfile expected ${expected} \
                  --from-file ${./jq}/findings.jq <<< "$nodes")

                if [ -n "$findings" ]; then
                  echo "$findings"
                  exit 1
                fi
              '';
            };
          in
          {
            # Headscale keeps who joined, and with which address, in a
            # database only its CLI writes. This says so when that has
            # drifted from what is written here: the unit fails, and a
            # failed unit is an alert.
            systemd.services.vpn-audit = {
              description = "Compare the tailnet with what was declared";
              after = [ "headscale.service" ];
              requires = [ "headscale.service" ];

              serviceConfig = {
                Type = "oneshot";
                ExecStart = lib.getExe audit;
              };
            };

            systemd.timers.vpn-audit = {
              wantedBy = [ "timers.target" ];

              timerConfig = {
                OnBootSec = "2m";
                OnUnitActiveSec = "1m";
              };
            };

            services.headscale = {
              enable = true;
              address = "127.0.0.1";
              inherit port;

              settings = {
                server_url = url;
                metrics_listen_addr = "127.0.0.1:${toString metrics-port}";

                # The proxy says who is asking. Without this every request
                # is logged as coming from this machine.
                trusted_proxies = [
                  "127.0.0.1/32"
                  "::1/128"
                ];

                log.format = "json";

                policy = {
                  mode = "file";

                  path = (pkgs.formats.json { }).generate "policy.json" (
                    policy.lib.compile { inherit nodes grants egress; }
                  );
                };

                # The lab relays for itself. With the house offline there
                # is nothing left to reach, so a relay elsewhere would
                # carry nothing.
                derp = {
                  urls = [ ];

                  server = {
                    enabled = true;
                    region_id = 900;
                    region_code = zone.datacenter;
                    region_name = zone.datacenter;
                    stun_listen_addr = "[::]:${toString relay-port}";

                    # The relay is reached over IPv4 alone. From inside its
                    # name has no IPv6 address, and every machine said so
                    # in its log several times a minute.
                    ipv6 = "none";
                  };
                };

                dns = {
                  magic_dns = true;
                  base_domain = zone.tailnet;

                  # A machine keeps the resolver it has, and asks the
                  # lab's only for the names the lab answers.
                  override_local_dns = false;
                  nameservers.split = lib.genAttrs authority.suffixes (_: [ input.resolver ]);
                };
              };
            };
          }
        ))
      ];
  });

  unit = define.group (input: {
    type = input-type;

    includes = [
      (vpn.server.main { inherit (input) resolver; })
      (vpn.server.offers { inherit (input) subdomain; })
    ];
  });
}
