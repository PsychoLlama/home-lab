# Home Lab

NixOS configurations for my home lab infrastructure.

## Architecture

`flake.nix` declares inputs. `outputs.nix` is every output, in one file.

The lab itself is described in `units/` with [rhizome](https://github.com/PsychoLlama/rhizome.nix): one tree per datacenter (`units/nova/`) holding everything in it. `outputs.nix` evaluates it once and reads everything from the result: the colmena hive, the Terraform config, who decrypts which secret, and a graph.

- **`units/nova/`**: What exists. The datacenter (`default.nix`), its machines (`hosts/`), and things on the network that aren't ours to configure (`devices/`).
- **`units/hardware/`**, **`units/services/`**, **`units/stacks/`**: What a machine can be and run. A stack is a role specific to this lab (`router`, `file-server`); a service is smaller.
- **`units/platform/`**: The vocabulary. The `datacenter` and `host` levels and scopes, the channels units talk over, and the baseline every machine gets.
- **`units/lib/`**: Plain functions.
- **`modules/platforms/<platform>/lab/`**: NixOS and home-manager option modules that units turn on. They know nothing about other machines, or about units.

Services are moving out of `modules/platforms` and into their units, where input is typed by rhizome and including the unit is what enables it. `ntfy`, `dhcp`, `gateway` and `stacks/ingress/private` are done this way. DNS, discovery and the rest are not yet. Prefer it for anything new.

### Units

`rhizome.load` mirrors the directory: `units/services/ntfy.nix` is `units.services.ntfy`. A directory's `default.nix` sits beside its files. Files starting with `_` and `*.test.nix` are skipped.

Every file is an attrset, usually built with `rhizome.unit "<name>"`, which names each definition after its attribute (`dns.record`, `router.offers`).

- **`unit` is what you include**: `services.ntfy.unit`, `stacks.router.unit`, `nova.hosts.nas-001.unit`. It may be one component or a list of things that belong together; the consumer doesn't care which.
- Anything else is what the unit offers alongside: channels (`services.vpn.tag`), parts, values.
- A unit refers to its own definitions through its argument, named after it: `rhizome.unit "vpn" (vpn: { … vpn.tag … })`. Never `rec`.
- Input is `cfg`: `rhizome.component (cfg: { type.exit-node = …; })`.
- Build record types from the channels they carry: `name = host.name.type`, not `t.str`.
- Helpers that belong to a unit live in its `lib`: `dhcp.lib.client-id`, `dns.lib.authoritative`. `units/lib/` is for what belongs to none (`cidr`).
- A channel belongs to the unit that reads it: `dhcp.reservation` is in `services/dhcp`. `platform/` holds what several units read.

```nix
{ rhizome, units, ... }:

let
  inherit (units.platform) datacenter host ingress nixos prometheus;
  inherit (units.services) vpn;
in

rhizome.unit "ntfy" {
  unit = rhizome.component {
    uses = { inherit (datacenter) zone; inherit (host) name; };

    config = { zone, name }: [
      (vpn.tag "ntfy")
      (ingress.private { name = "ntfy.${zone.domain}"; backend = "${name}:2586"; tag = "ntfy"; })
      (prometheus.target { job = "ntfy"; host = name; port = 9095; tag = "ntfy"; })
      (nixos.module { services.ntfy-sh = { enable = true; /* … */ }; })
    ];
  };
}
```

### Devices

A device is a component in the datacenter, outside any host. It says what it needs, on the channel of the service that provides it: `dhcp.reservation` (a fixed address), `gateway.port-forward` (ports opened to the internet), `router.host-record` (a DNS name), `prometheus.target` (the ESP sensors).

### Talking between machines

A unit never looks at another machine's config. It writes to a channel, and whoever cares reads it. Channels bounded by the datacenter cross machines; channels bounded by the host stay on one.

| Channel | Written by | Read by |
| --- | --- | --- |
| `datacenter.zone`, `datacenter.networks` | the datacenter scope (networks arrive with everything derived from their CIDR) | anything |
| `host.name`, `host.system`, `host.address`, `host.keys` | the host scope | units on that host |
| `nixos.module` | every unit | `platform.nixos.unit`, which hands colmena a machine |
| `vpn.tag` | a unit, for its own host | `services.vpn`, which reports `vpn.node` to Terraform |
| `prometheus.target` | anything with metrics | `stacks.observability`, and Terraform for ACL grants |
| `ingress.private`, `ingress.public` | a service wanting a name | `stacks.ingress.private`, Terraform |
| `dhcp.reservation`, `gateway.port-forward`, `router.host-record` | devices in `nova/devices` | `services.dhcp`, `services.gateway`, `stacks.router` |
| `dhcp.discovery-prefix` | the router | `services.dhcp`, to record leases for service discovery |
| `dns.record` | `stacks.ingress.private` | the router's DNS |
| `dns.nameserver`, `dns.authority` | the router's DNS | the router's DHCP, Terraform |
| `secrets.recipients` | `secrets.use { file }` | `secrets.nix` |

So adding a service is one file: enable the module, then say where it listens, what to scrape and which tag it carries. The proxy, DNS, Prometheus and the tailnet ACL follow.

Rules worth knowing:

- Rhizome checks the whole tree before anything is built: a channel nobody reads, a value nobody provides, and cycles between channels are errors.
- A component that both reads a datacenter channel and writes one makes every channel it writes depend on every channel it reads. If that forms a cycle, split it: see `offers` beside `main` in `units/stacks/router.nix`.
- If the list of emissions depends on what was read (one `dns.record` per route), declare `emits`.
- `just graph` draws who writes what to whom, as `lab.svg`.

### Secrets

A unit that reads an `.age` file says so with `secrets.use { file = "path/from/repo/root.age"; }`, beside the config that reads it. `secrets.nix` encrypts each file to the admin key and to the machines that asked.

## Testing

VM tests are flake checks. Run them all with `nix flake check`, or one by name:

```sh
just test dhcp  # units/services/dhcp/_vm-test.nix
```

A unit's VM test sits beside it as `_vm-test.nix` and is listed in `outputs.nix`. It describes its machines as a tree, the same way the lab is described, using the stand-in scopes in `units/platform/test.nix`:

```nix
nodes = test.nodes (
  test.datacenter { networks.test.cidr = "10.0.5.3/24"; } [
    (test.host { name = "server"; } [
      (dhcp.unit { interfaces.test = "eth1"; })
      (dhcp.reservation { address = "10.0.5.68"; mac = "…"; })
      (nixos.module { virtualisation.vlans = [ 1 ]; })
    ])
    (test.host { name = "client"; } [ (nixos.module { /* … */ }) ])
  ]
);
```

A test host gets only what the test gives it: no baseline, no VPN. Tests for services still in `modules/platforms` live in `modules/platforms/nixos/tests/` and set `lab.*` options directly.

### Unit Tests

- Powered by `nix-unit`, grouped by filename.
- Run with `just test-unit [file_path]`. Omitting the arg runs all of them.
- Files matching `{name}.test.nix` under `units/` and `modules/` load automatically. Each receives `{ lib, rhizome, units }`.
- Co-locate unit tests with the file they test and a symmetric name.
- Useful for standalone Nix functions with significant complexity (rare).

## Building

Test builds locally with colmena:

```sh
colmena build --on @rpi4        # all rpi4 devices
colmena build --on rpi4-001     # specific host
colmena build --on nas-001      # NAS device
```

## Deploying

Always use `test` activation (not `switch`) unless explicitly asked:

```sh
colmena apply test --on rpi4-001
```

This activates the config without adding it to the boot menu - safer for remote changes.

**Note:** Do not use `--evaluator streaming` with `colmena apply`. It has a bug where it silently skips the build/deploy phase after evaluation, reporting success without actually deploying. Safe to use with `colmena build` only.

## Formatting

Always run `just fmt` before committing.

## Infrastructure

OpenTofu (`tofu`) manages external infrastructure in `terraform/`:

- **Cloudflare**: DNS for `selfhosted.city`
- **Tailscale**: ACL policies

HCL files in `terraform/*.tf` consume JSON assembled from channels by `units/platform/terraform.nix`. Ingress routes become DNS records, tags and scrape targets become ACL grants. It needs no machine to be evaluated, so it is cheap: `nix eval --json .#terraform`.

```sh
just terraform build-inputs  # Generate terraform/config.json from Nix
just terraform apply         # Generate + apply
```

Credentials come from `TF_VAR_*` env vars (see `.env`).

Tailscale bypasses the firewall, so don't open ports for inter-host traffic.

## Tools

- Use `tofu`, not `terraform`
- Use `doggo`, not `dig`
- SSH targets run nushell—prefix commands with `bash -c '...'`
