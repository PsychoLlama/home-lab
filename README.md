# Home Lab

A set of [NixOS](https://nixos.org/) modules turning cheap hardware into a self-hosting powerhouse of technical debt.

I'm a terrible sysadmin but it's a fun way to burn weekends.

## Notable Bits

### The Router

The router module configures a router (nat, dhcp, dns, ...) and manages the network for everything else in the lab.

Losing the network brings big sadness so those components are heavily tested.

Run 'em with `just test <directory>`:

```bash
# Example:
just test roots/platform/services/dns
```

Each test is a `vm.test.nix` beside the unit it covers, under [`roots/platform`](https://github.com/PsychoLlama/home-lab/tree/main/roots/platform). Or, cripple your machine by running all the tests:

```bash
nix flake check
```

### File Server

A [little CM3588 with SSDs](https://blog.psychollama.io/nixos-on-a-cm3588/) cosplaying as a file server. Manages a ZFS pool with Syncthing, Restic backups, metrics, logs, and the hopes and dreams of the american people.

### Observability Stack

Grafana in a trenchcoat.

### Home Automation

Home Assistant with permission grants to my most private data, yeeted into Grafana, and thrown with reckless abandon into Claude via MCP.

### VPN

Split-horizon DNS over my `selfhosted.city` domain. Internal services are only accessible over the tailnet, and public services routed through a Caddy ingress. The tailnet is self-hosted with Headscale: each machine joins as itself, and who reaches whom is compiled from what the services ask for. I understood how it worked, once.

## Project Structure

- `platform`: What a machine can be given, described with [rhizome](https://github.com/PsychoLlama/rhizome.nix). It knows nothing of this lab.
  - `hardware`, `services`, `programs`: What a machine can be and run.
  - The rest: Levels, shared channels, and what turns a description into machines.
- `nova`: This lab, built from the platform.
  - `hosts`, `devices`: The datacenter's machines, and the devices on its network.
  - `stacks`: The roles a machine plays.
- `dashboards`: What the lab looks like in Grafana, a file for each board.
- `terraform`: Dashboards, configured from the same description.

## Inspiration

The Nix Tradition is reading source code until you figure it out. Here are resources that helped me.

- [bitte](https://github.com/input-output-hk/bitte)
- [hlissner's dotfiles](https://github.com/hlissner/dotfiles/)
- [ideas for a NixOS router](https://francis.begyn.be/blog/nixos-home-router)
