# Home Lab

NixOS configurations for my home lab infrastructure.

## Architecture

`flake.nix` declares inputs and every output.

The lab itself is described in `units/` with [rhizome](https://github.com/PsychoLlama/rhizome.nix): one tree per datacenter (`units/nova/`) holding everything in it. `flake.nix` evaluates it once and reads everything from the result: the colmena hive, the Terraform config, who decrypts which secret, and a graph.

- **`units/nova/`**: What exists. The datacenter (`default.nix`), its machines (`hosts/`), and things on the network that aren't ours to configure (`devices/`).
- **`units/hardware/`**, **`units/services/`**, **`units/stacks/`**, **`units/programs/`**: What a machine can be and run. A stack is a role specific to this lab (`router`, `file-server`); a service is smaller; a program is for whoever logs in.
- **`units/platform/`**: The vocabulary. The `datacenter`, `host` and `user` scopes and instances, the facts and collections units talk over, and the baseline every machine gets.

There are no NixOS option modules. A service is a unit: its input is typed by rhizome, including it is what enables it, and it writes straight to `nixos.module`. What others need to know about it is a value (`dns.values.metrics-port`, `zfs.values.decryption-target`), a fact or a collection.

### Units

`rhizome.load` mirrors the directory: `units/services/ntfy.nix` is `units.services.ntfy`. A directory's `default.nix` sits beside its files, and may not share a name with one. Files starting with `_` and `*.test.nix` are skipped.

Every file receives `define`, the builders; `self`, what the file returns; and `types`, for typing input, facts and collections. A file returns an attrset, and `load` checks it:

- Every attribute is a definition made with `define`, and takes its name from the attribute and the file's path: `tag = define.collection { … }` in `units/services/vpn` is `services.vpn.tag`.
- Two attributes are not definitions: `lib` holds functions (`dhcp.lib.client-id`, `test.lib.vm`) and `values` holds constants (`dns.values.metrics-port`, `router.values.interfaces`).

Conventions:

- **`unit` is what you include**: `services.ntfy.unit`, `stacks.router.unit`, `nova.hosts.nas-001.unit`. It is one unit, or a group of things that belong together; the consumer doesn't care which.
- Anything else is what the unit offers alongside: facts and collections (`services.vpn.tag`), parts, `lib`, `values`.
- A file refers to its own definitions through `self`, aliased to the file's name in its `let`: `vpn = self;`, then `vpn.tag`. Never `rec` or a `let` binding of a definition: it has no name until the file has returned it.
- A unit is a record. What it states goes in `provides`.
- A definition that takes input is a function of it, typed by `type`: `define.unit (input: { type.exit-node = …; })`.
- A group holds members and may take input, but reads nothing: `define.group { includes = [ … ]; }`.
- A scope declares nothing: `define.scope { }`. What sits inside what is decided by the tree, so a host is in a datacenter because its instance is among the datacenter's members.
- An instance is made from its scope: `host.scope.instance (input: { … })`. Using one takes its input, then its members: `host.instance { name = "nas"; } [ … ]`. A host file exports exactly that as its `unit`.
- One value is a fact: `define.fact { scope; type; }`, stated exactly once, or at most once with a `default`. Any number of values is a collection: `define.collection { scope; type; }`, read as a list unless it has a `combine`. `allow-unread = true` lets either go unread.
- Build record types from the facts they carry: `name = host.name.type`, not `t.str`.
- What belongs to no unit is a file in `units/platform/` exporting only `lib` (`network`).
- A fact or collection belongs to the unit that reads it: `dhcp.reservation` is in `services/dhcp`. `platform/` holds what several units read.

```nix
{ units, define, ... }:

let
  inherit (units.platform) datacenter host ingress nixos prometheus;
  inherit (units.services) vpn;
in

{
  unit = define.unit {
    uses = { inherit (datacenter) zone; inherit (host) name; };

    provides = { zone, name }: [
      (vpn.tag "ntfy")
      (ingress.private { name = "ntfy.${zone.domain}"; backend = "${name}:2586"; tag = "ntfy"; })
      (prometheus.target { job = "ntfy"; host = name; port = 9095; tag = "ntfy"; })
      (nixos.module { services.ntfy-sh = { enable = true; /* … */ }; })
    ];
  };
}
```

### Devices

A device is a unit in the datacenter, outside any host. It says what it needs by adding to a collection of the service that provides it: `dhcp.reservation` (a fixed address), `gateway.port-forward` (ports opened to the internet), `discovery.host-record` (a DNS name), `prometheus.target` (the ESP sensors).

### Talking between machines

A unit never looks at another machine's config. It states a fact or adds to a collection, and whoever cares reads it. What is scoped to the datacenter crosses machines; what is scoped to the host stays on one.

| Fact or collection | Stated by | Read by |
| --- | --- | --- |
| `datacenter.zone`, `datacenter.networks` | the datacenter instance (networks arrive with everything derived from their CIDR, and their IPv6 `subnet-id`) | anything |
| `host.name`, `host.system`, `host.address`, `host.keys` | the host instance | units on that host |
| `user.name` | the user instance, inside a host | units set up for that user |
| `home.file` | a unit wanting a file in the user's home directory | `platform.home`, which links it there when the system activates |
| `nixos.module` | every unit | `platform.nixos.unit`, which hands colmena a machine |
| `vpn.tag` | a unit, for its own host | `services.vpn`, which reports `vpn.node` to Terraform |
| `prometheus.target` | anything with metrics | `stacks.observability`, and Terraform for ACL grants |
| `ingress.private`, `ingress.public` | a service wanting a name | `stacks.ingress.private`, Terraform |
| `dhcp.reservation`, `gateway.port-forward`, `discovery.host-record` | devices in `nova/devices` | `services.dhcp`, `services.gateway`, `services.discovery` |
| `discovery.registry` | `services.discovery` | `services.dhcp`, to record leases, and `services.dns`, to serve them |
| `dns.record` | `stacks.ingress.private` | the router's DNS |
| `dns.nameserver`, `dns.authority` | the router's DNS | the router's DHCP, Terraform |
| `secrets.recipients` | `secrets.use { file }` | `secrets.nix` |

So adding a service is one file: enable the module, then say where it listens, what to scrape and which tag it carries. The proxy, DNS, Prometheus and the tailnet ACL follow.

Rules worth knowing:

- Rhizome checks the whole tree before anything is built: a value nobody reads, a fact nobody provides, and cycles between them are errors.
- A unit that both reads something scoped to the datacenter and provides something makes everything it provides depend on everything it reads. If that forms a cycle, split it: see `offers` beside `main` in `units/stacks/router.nix`.
- What a unit provides to can't depend on what it read. For a number of values that does (one `dns.record` per route), use one emission: `dns.record.each [ … ]`.
- `just graph` draws who writes what to whom, as `nova.svg`.

### Home directories

NixOS manages nothing under `/root` or `/home`. A unit that needs a file there states it inside a user:

```nix
user.instance { name = "root"; } [
  (home.file { path = ".config/app/config.toml"; source = ./config.toml; })
]
```

- `source` is a path, or a function from `pkgs` to one. The file is a link to it.
- `platform.home` writes a manifest per user, and `link.nu` applies it as that user on activation: it plans every change first, then makes them.
- A file no longer declared is removed. A file Nix didn't put there is never replaced: it fails the activation, and nothing is changed.
- The manifest's format is also the format of the state saved in each home directory. Changing its `version` makes every machine forget its links: add a `type` or a field instead.
- The user instance doesn't create the account.

### IPv6

Dual-stack. IPv4 is the stable internal plane: host addresses, reservations and discovery records are IPv4 only. IPv6 is for reaching the internet.

- No IPv6 address is written in Nix. `services.gateway` asks the ISP for a prefix, and each network gets the /64 of it named by its `ipv6.subnet-id`. Devices configure themselves from router advertisements. There is no DHCPv6 server.
- The prefix is the ISP's and may change. Never hardcode an address from it.
- An ISP may delegate less than asked. Networks are served in order of `subnet-id`, and the rest stay on IPv4.
- These addresses are public. The gateway forwards nothing inbound unless a `gateway.port-forward` says so, naming the device's `mac`: over IPv6 the gateway learns which addresses the device uses and opens the ports to those alone.
- The gateway runs nftables. Rules are text, kept to a few lines in `services/gateway`, and checked at build time.

### Secrets

A unit that reads an `.age` file says so with `secrets.use { file = "path/from/repo/root.age"; }`, beside the config that reads it. `secrets.nix` encrypts each file to the admin key (`baseline.values.keys.admin`) and to the machines that asked.

## Testing

VM tests are flake checks. Run them all with `nix flake check`, or one by name:

```sh
just test dhcp  # units/services/dhcp/vm-test.nix
```

A VM test is a `vm-test.nix` beside the unit it covers, listed in `units/tests.nix`. Its `unit` is a unit that provides `test.check`, and each one collected becomes a flake check of the same name. It describes its machines as a tree, the same way the lab is described, using the stand-in instances in `units/platform/test.nix`:

```nix
test.lib.vm "dhcp" {
  tree = test.datacenter { networks.test.cidr = "10.0.5.3/24"; } [
    (test.host { name = "server"; } [
      (dhcp.unit { interfaces.test = "eth1"; })
      (dhcp.reservation { address = "10.0.5.68"; mac = "…"; })
      (nixos.module { virtualisation.vlans = [ 1 ]; })
    ])
    (test.host { name = "client"; } [ (nixos.module { /* … */ }) ])
  ];

  script = "…";
}
```

A test host gets only what the test gives it: no baseline, no VPN.

### Unit Tests

- Powered by `nix-unit`, grouped by filename.
- Run with `just test-unit [file_path]`. Omitting the arg runs all of them.
- Files matching `{name}.test.nix` under `units/` load automatically. Each receives `{ lib, rhizome, units }`.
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

The router (`rpi4-001`) is the house's internet. Before activating a change to its networking, schedule a reboot on it as a way back, and cancel it once the change is seen working:

```sh
ssh root@rpi4-001 "bash -c 'systemd-run --on-active=10m --unit=deploy-rollback systemctl reboot'"
colmena apply test --on rpi4-001
ssh root@rpi4-001 "bash -c 'systemctl stop deploy-rollback.timer'"
```

If the tailnet is what broke, the router still answers SSH on its LAN addresses (`10.0.1.1` from the home network).

**Note:** Do not use `--evaluator streaming` with `colmena apply`. It has a bug where it silently skips the build/deploy phase after evaluation, reporting success without actually deploying. Safe to use with `colmena build` only.

## Formatting

Always run `just fmt` before committing.

## Infrastructure

OpenTofu (`tofu`) manages external infrastructure in `terraform/`:

- **Cloudflare**: DNS for `selfhosted.city`
- **Tailscale**: ACL policies

HCL files in `terraform/*.tf` consume JSON assembled from collections by `units/platform/terraform.nix`. Ingress routes become DNS records, tags and scrape targets become ACL grants. It needs no machine to be evaluated, so it is cheap: `nix eval --json .#terraform`.

```sh
just terraform build-inputs  # Generate terraform/config.json from Nix
just terraform apply         # Generate + apply
```

Credentials come from `TF_VAR_*` env vars (see `.env`).

Tailscale bypasses the firewall (`services.vpn` trusts `tailscale0`), so don't open ports for inter-host traffic.

## Tools

- Use `tofu`, not `terraform`
- Use `doggo`, not `dig`
- SSH targets run nushell—prefix commands with `bash -c '...'`
