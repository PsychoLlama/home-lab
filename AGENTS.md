# Home Lab

NixOS configurations for my home lab infrastructure.

## Architecture

`flake.nix` declares inputs, loads the roots and evaluates one tree. Every output is stated by a unit in it.

The lab is described with [rhizome](https://github.com/PsychoLlama/rhizome.nix). Each directory of `roots/` is one `rhizome.load` root, exported as `rhizome.roots.<name>`. Later ones build on earlier ones.

- **`roots/platform/`**: Capabilities. What a machine can be given. A capability takes every decision as input and makes none.
  - `datacenter`, `host`, `user`: the scopes and their facts. `nixos`, `home`, `secrets`: what turns a tree into machines.
  - `hardware/`, `services/`, `programs/`: what a machine can be and run. A program is for whoever logs in.
  - `ingress`, `metrics`: what several units talk over.
- **`roots/nova/`**: This lab. Every decision is made here.
  - `default.nix`, `hosts/`, `devices/`: what exists. The datacenter, its machines, and things on the network that aren't ours to configure.
  - `hosts/default.nix`: what every machine gets (the baseline, the tailnet, root's shell), and the instance each is made from.
  - `terraform.nix`: what the lab's cloud resources are told about it.
  - `stacks/`: how it is run. A stack is a role (`router`, `file-server`) built from services.
- **`roots/flake/`**: What the flake returns, read from the lab: the colmena hive, the Terraform config, who decrypts which secret, the unit tests.
  - `per-system/`: VM tests, packages, the dev shell, the graph.

`nixpkgs` and `flake`, as unit file arguments, are the roots rhizome ships (`inputs.rhizome.roots`).

- A machine is built from the package set it sits in: nova wraps its hosts in a `nixpkgs.instance`, one per system.
- An output is stated as `flake.output`, or `flake.per-system.package` and `dev-shell`. Nothing is added to `flake.nix`.

The platform is loaded first and cannot see nova. Nothing in it names a host, an address or a domain, and it holds no secrets: a service that needs one takes the file as input.

### Capabilities and decisions

`roots/platform/` is what could be true of any lab. `roots/nova/` is what is true of this one. To place something, ask whether another lab would answer differently.

- A decision is nova's: a name, a domain, an address, a tag, who may reach what, which machine runs it, how often, whether at all.
- A capability receives a decision as typed input, or leaves it to a stack to state. It never picks one, not even as a default that names something.
- A capability states what is true of itself once it runs: that it listens here, serves metrics there, answers DNS at this address. Given its input, that is a fact and not a choice.
- What a stack must know to decide on a capability's behalf is a `values` constant: `unifi.values.port`, for the stack that gives it a name.
- A stack is where decisions meet: it includes capabilities, hands them input, and states what follows from the role (`vpn.tag "router"`, an `ingress.private` route).
- Policy about the lab as a whole (the tailnet ACL) is derived in `roots/nova/terraform.nix`, from what was stated.

There are no NixOS option modules. A service is a unit: its input is typed by rhizome, including it is what enables it, and it writes straight to `nixos.module`. What others need to know about it is a value (`unifi.values.port`, `restic-server.values.port`), a fact or a collection.

### Units

`rhizome.load` mirrors each directory: `roots/platform/services/ntfy.nix` is `services.ntfy`, and `roots/nova/stacks/router.nix` is `stacks.router`. A directory's `default.nix` sits beside its files, and may not share a name with one. Files starting with `_` and `*.test.nix` are skipped.

Every file receives `define`, the builders; `self`, what the file returns; `types`, for typing input, facts and collections; and `root`, the root it is in. A file in `roots/nova/` also receives `platform`, and one in `roots/flake/` both `platform` and `nova`. A file returns an attrset, and `load` checks it:

- Every attribute is a definition made with `define`, and takes its name from the attribute and the file's path: `tag = define.collection { … }` in `roots/platform/services/vpn` is `services.vpn.tag`.
- Two attributes are not definitions: `lib` holds functions (`dhcp.lib.client-id`, `test.lib.nodes`) and `values` holds constants (`unifi.values.port`, `router.values.interfaces`).

Conventions:

- **`unit` is what you include**: `services.ntfy.unit`, `stacks.router.unit`, `hosts.nas-001.unit`. It is one unit, or a group of things that belong together; the consumer doesn't care which.
- Anything else is what the unit offers alongside: facts and collections (`services.vpn.tag`), parts, `lib`, `values`.
- A file refers to its own definitions through `self`, aliased to the file's name in its `let`: `vpn = self;`, then `vpn.tag`. When the last name alone says little, alias the path: `ingress.private = self;` in `stacks/ingress/private`. Never `rec` or a `let` binding of a definition: it has no name until the file has returned it.
- A unit is a record. What it states goes in `provides`.
- A definition that takes input is a function of it, typed by `type`: `define.unit (input: { type.exit-node = …; })`.
- A group holds members and may take input, but reads nothing: `define.group { includes = [ … ]; }`.
- A scope declares nothing: `define.scope { }`. What sits inside what is decided by the tree, so a host is in a datacenter because its instance is among the datacenter's members.
- An instance is made from its scope: `platform.host.scope.instance (input: { … })`. A scope may have several: `hosts.instance` for the lab's machines, `test.host` for a bare one. Using one takes its input, then its members: `hosts.instance { name = "nas"; } [ … ]`. A host file exports exactly that as its `unit`.
- One value is a fact: `define.fact { scope; type; }`, stated exactly once, or at most once with a `default`. Any number of values is a collection: `define.collection { scope; type; }`, read as a list unless it has a `combine`.
- Build record types from the facts they carry: `name = host.name.type`, not `t.str`.
- What belongs to no unit is a file in `roots/platform/` exporting only `lib` (`network`).
- A fact or collection belongs to the unit that reads it: `dhcp.reservation` is in `services/dhcp`. What several units read sits at the top of `roots/platform/`.

```nix
{ lib, types, root, define, ... }:

let
  inherit (root) datacenter host ingress metrics nixos;
in

{
  unit = define.unit (input: {
    type = { subdomain = types.str; metrics = types.default types.bool false; };
    uses = { inherit (datacenter) zone; inherit (host) name; };

    provides = { zone, name }: [
      (ingress.private { name = "${input.subdomain}.${zone.domain}"; backend = { host = name; port = 2586; }; })
      (lib.optional input.metrics (metrics.scrape { job = "ntfy"; host = name; port = 9095; }))
      (nixos.module { services.ntfy-sh = { enable = true; /* … */ }; })
    ];
  });
}
```

### Devices

A device is a unit in the datacenter, outside any host. It says what it needs by adding to a collection of the service that provides it: `dhcp.reservation` (a fixed address), `gateway.port-forward` (ports opened to the internet), `discovery.host-record` (a DNS name), `metrics.scrape` (the ESP sensors).

### Talking between machines

A unit never looks at another machine's config. It states a fact or adds to a collection, and whoever cares reads it. What is scoped to the datacenter crosses machines; what is scoped to the host stays on one.

| Fact or collection | Stated by | Read by |
| --- | --- | --- |
| `datacenter.zone`, `datacenter.networks` | the datacenter instance (networks arrive with everything derived from their CIDR, and their IPv6 `subnet-id`) | anything |
| `host.name`, `host.address`, `host.keys` | the host instance | units on that host |
| `nixpkgs.set`, `nixpkgs.system` | the `nixpkgs.instance` around the hosts, or a system of the flake | a unit that needs a package outside a module, `platform.nixos.unit`, the flake's per-system units |
| `nixos.machine`, `test.vm`, `terraform.config` | each host, a unit with a VM test, `nova.terraform` | `roots/flake`, which returns them as outputs |
| `user.name` | the user instance, inside a host | units set up for that user |
| `home.file`, `home.xdg.config.file` | a unit wanting a file in the user's home directory, or under its `.config` | `platform.home`, which links it there when the system activates |
| `nixos.module` | every unit | `platform.nixos.unit`, which states a `nixos.machine` |
| `vpn.tag` | a stack, naming the role it gives its host | `services.vpn`, which reports `vpn.node` to Terraform |
| `metrics.scrape` | anything with metrics | `stacks.observability`, and Terraform for ACL grants |
| `ingress.private`, `ingress.public` | a service wanting a name | `services.proxy`, which serves each from a listener of its own, Terraform |
| `dhcp.reservation`, `gateway.port-forward`, `discovery.host-record` | devices in `roots/nova/devices`, and `stacks.ingress.public` for the proxy | `services.dhcp`, `services.gateway`, `services.discovery` |
| `discovery.registry` | `services.discovery` | `services.dhcp`, to record leases, and `services.dns`, to serve them |
| `dns.record` | `stacks.ingress.private` | the router's DNS |
| `dns.hosts` | a stack with a hosts file to answer from (`router.blocklist`) | `services.dns` on that host |
| `dns.nameserver`, `dns.authority` | the router's DNS | the router's DHCP, Terraform |
| `secrets.recipients` | `secrets.use { name; file; }` | `secrets.nix` |

So adding a service is one file: enable the module, then say where it listens and what to scrape. The proxy, DNS, Prometheus and the tailnet ACL follow.

Rules worth knowing:

- Rhizome checks the whole tree before anything is built: a value nobody reads, a fact nobody provides, and cycles between them are errors.
- Leave that check on. `allow-unread` is only for the `host` facts, which an instance states whether or not its units care.
- A tree that states something it has no reader for says so where it is stated: `(rhizome.discard dns.authority)`. Tests do this; the lab shouldn't need to.
- A unit that both reads something scoped to the datacenter and provides something makes everything it provides depend on everything it reads. If that forms a cycle, split it: see `offers` beside `main` in `roots/nova/stacks/router.nix`.
- What a unit provides to can't depend on what it read. For a number of values that does (one `dns.record` per route), use one emission: `dns.record.each [ … ]`.
- `just graph` draws who writes what to whom, as `nova.svg`.

### Home directories

NixOS manages nothing under `/root` or `/home`. A unit that needs a file there states it inside a user:

```nix
user.instance { name = "root"; } [
  (home.xdg.config.file { path = "app/config.toml"; source = ./config.toml; })
  (home.file { path = ".ssh/config"; source = ./ssh-config; })
]
```

- `home.xdg.config.file` takes a path from `.config`, and `home.file` one from the home directory. Prefer the first.
- `source` is a path. A unit that builds one reads `nixpkgs.set`.
- It works as `/etc` does. A user's files are one tree at `/etc/home-files/<user>`, swapped whole with each generation, and each file at home is a link to its place in it. A change of content never touches the home directory.
- `platform.home` writes a manifest of those links per user, and `link.py` applies it as that user on activation: it plans every change first, then makes them.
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

A unit that reads an `.age` file says so once, beside the config that reads it:

```nix
(secrets.use { name = "api-token"; file = ./api-token.age; owner = "caddy"; })
```

- The machine decrypts it on activation. Read it at `config.age.secrets.<name>.path`.
- `secrets.nix` encrypts each file to the admin key (`hosts.values.keys.admin`) and to the machines that asked.
- A capability takes the file as input and gives it to `secrets.use` itself. Never write `age.secrets` directly.

## Testing

VM tests are flake checks, named by the directory they are in. Run them all with `nix flake check`, or one:

```sh
just test roots/platform/services/dhcp  # roots/platform/services/dhcp/vm.test.nix
```

A VM test is a `vm.test.nix` beside the unit it covers. The unit states it with what else it provides, and every test stated in the lab's tree becomes a flake check:

```nix
provides = [
  (nixos.module { /* … */ })
  (test.vm ./vm.test.nix)
];
```

- Nothing registers a test. It runs because the lab uses the unit.
- A unit nothing in `roots/nova/` includes has its test left out.
- The file is not a unit file: it is a function of `lib`, `pkgs`, `rhizome` and `root` returning `tree` and `script`.
- `pkgs` is the set the test is built with. Units in the test read the same one as `nixpkgs.set`.
- One test per directory. A unit that is a single file becomes a directory to hold its test.

It describes its machines as a tree, the same way the lab is described, using the stand-in instances in `roots/platform/test.nix`:

```nix
{ root, ... }:

let
  inherit (root) nixos test;
  inherit (root.services) dhcp;
in

{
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

A test host gets only what the test gives it: no baseline, no VPN. The test datacenter discards its own zone and networks, and a test discards what its units announce to nobody.

### Unit Tests

- Powered by `nix-unit`, grouped by filename.
- Run with `just test-unit [file_path]`. Omitting the arg runs all of them.
- Files matching `{name}.test.nix` under `roots/platform/` or `roots/nova/` load automatically, except `vm.test.nix`. Each receives `lib`, `rhizome` and the `root` it is in, and `platform` under `roots/nova/`.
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

To see what a machine is running, ask it. `lab version` reports the commit of this repo and of nixpkgs its system was built from, whether it was a `test` or a `switch`, and whether a new kernel is waiting on a reboot.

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

- **Tailscale**: ACL policies

HCL files in `terraform/*.tf` consume JSON assembled from collections by `roots/nova/terraform.nix`. Routes and scrape targets become ACL grants. It needs no machine to be evaluated, so it is cheap: `nix eval --json .#terraform`.

```sh
just terraform build-inputs  # Generate terraform/config.json from Nix
just terraform apply         # Generate + apply
```

Credentials come from `TF_VAR_*` env vars (see `.env`).

Cloudflare hosts DNS for `selfhosted.city`, and no machine of its is in the way. The lab writes there itself: the proxy for certificates, and `services.cloudflare-ddns` to point public names at the house.

Tailscale bypasses the firewall (`services.vpn` trusts `tailscale0`), so don't open ports for inter-host traffic.

The tailnet ACL:

- Every machine carries a tag of its own name (`tag:nas-001`). Grants for routes and scrapes are derived from the `host` each names, so a unit never states a tag for them.
- `vpn.tag` is for a role the ACL names by hand in `terraform/tailscale.tf`: `router`, `ingress`, `monitoring`.

## Tools

- Use `tofu`, not `terraform`
- Use `doggo`, not `dig`
- SSH targets run nushell—prefix commands with `bash -c '...'`
