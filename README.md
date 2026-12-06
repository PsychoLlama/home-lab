# Home Lab

<!--
  AGENTS: pls don't edit this file unless there's a mistake, e.g. a broken link.
  It doesn't have to document everything. It's just an overview meant for humans.
-->

A set of [NixOS](https://nixos.org/) modules turning cheap hardware into a self-hosting powerhouse of technical debt.

I'm a terrible sysadmin but it's a fun way to burn weekends.

## Structure

The lab's built on [Rhizome](https://github.com/PsychoLlama/rhizome.nix), my Nix meta-framework. It's organized into [`roots/`](https://github.com/PsychoLlama/home-lab/tree/main/roots/):

- `roots/platform`: Core capabilities, testable and unopinionated. It turns concrete implementations into abstract DSLs. For example, Kea is wrapped into a generic interface for DHCP.
- `roots/nova`: Business logic. It composes the platform into an opinionated deployment.

## Notable Bits

### Router

A raspi 4 with ethernet dongles fools my ISP into trusting me with internet. Turns out NixOS makes a pretty great router. I was inspired by [this blog post](https://francis.begyn.be/blog/nixos-home-router).

Components:

- DNS: [CoreDNS](https://coredns.io/)
- DHCP: [Kea](https://www.isc.org/kea/)
- Firewall: [nftables](https://netfilter.org/projects/nftables/)

It's hooked to a UniFi AP with a few SSIDs and subnets. VLAN isolation gives a speed bump to any mischievous IoT devices.

### VPN

Self-hosted tailnet built on [Headscale](https://github.com/juanfont/headscale). Pretty much everything routes through it.

### Storage

A [little CM3588 with SSDs](https://blog.psychollama.io/nixos-on-a-cm3588/) cosplaying as a beefy NAS. It's a RAIDZ pool with all the ZFS magic enabled.

I use it for backups, observability data, and a little data warehousing.

### Observability

Grafana on the frontend, [Victoria suite](https://victoriametrics.com/) on the backend for logs, metrics, and traces.

A few janky [ESP32 devices](https://github.com/PsychoLlama/outpost) around the house report sensor data.

### Data Warehouse

ETL jobs copy my data out of the cloud, archive it, and materialize it into Postgres.

### Automation

Home Assistant. Sometimes I feel like the only person alive who _doesn't_ like Home Assistant.

Its days are numbered.

### Testing

NixOS VM tests support my one nine of uptime. They catch subtle breakage before a deploy.

Run 'em with `just test <directory>`:

```bash
# Example:
just test roots/platform/services/dns
```

Each test is a `vm.test.nix` beside the unit it covers, under [`roots/platform`](https://github.com/PsychoLlama/home-lab/tree/main/roots/platform). Or, cripple your machine by running all the tests:

```bash
nix flake check
```

## Inspiration

The Nix Tradition is reading source code until you figure it out. Here are resources that helped me.

- [bitte](https://github.com/input-output-hk/bitte)
- [hlissner's dotfiles](https://github.com/hlissner/dotfiles/)
- [ideas for a NixOS router](https://francis.begyn.be/blog/nixos-home-router)
