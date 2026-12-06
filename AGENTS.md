# Stack

- Rhizome: My nix framework.
- `nixos-rebuild`: NixOS, each host building its own system.
- Agenix: For secrets management.
- nix-unit: For unit testing complex Nix logic.
- Hosts: Low-end aarch64 devices.

## Goals

- Preserve iteration speed. Eval/deploys stay fast.
- Avoid duplicate `nixpkgs` evals. Share between compatible machines, `follows` for inputs.
- No `flake.lock` duplicates without a strong reason.
- Code is optimized for understanding and clarity, including file structure.
- Secure: hardened against the internet and reasonably secure against other devices on the LAN.
- Consistent: if a change would benefit the whole, then it is applied to the whole.

## Invariants

Stop and discuss if a change would break any of these invariants.

- No metastable systems.
- NixOS rollbacks stay safe. No change risks permanently breaking a node.
- No dead code or unused features left in the repo.
- No node evaluates the config of another. Shared values travel through Rhizome instead.
- No IFD.

## Structure

### `roots/platform`

- Owns capabilities free of business logic and cleanly testable.
- Abstracts concrete implementations with semantic intent. Example: `platform.dns`, not `platform.coredns`.
- APIs are constrained. They support behavior we need, not the full power of the underlying implementation.
- APIs are structured and declarative. Their meaning is clear and hard to misuse.
- For implementations with unstructured config, it may abstract it with unit-tested Nix DSLs.
- Does not assume `roots/nova` as sole consumer. Another instance could plausibly use these tools.
- Builds on the roots rhizome ships: `host`, `user`, `nixpkgs`, `flake`. It adds to their scopes and never restates them.

### `roots/nova`

- "Nova": code name of the lab's datacenter.
- Owns business logic. Composes over `roots/platform`.
- Owns secrets and provides them to the platform.
- Rarely tested in VMs, as it often assumes too much. Uses `assertions` when pragmatic.

### `roots/dashboards`

- One file per Grafana dashboard. Not beside the service it watches.
- A tree of its own, evaluated only for `terraform/`. A deploy never pays for it.
- Reads what it needs of the lab from unscoped facts in `roots/nova`, restated in `roots/flake/rhizome.nix`.
- `_lib/`: the DSL boards are written in, exposed as `dashboards.lib`.

### `roots/flake`

- Thin: owns nix flake outputs and integration with other tools, e.g. agenix.
- Builds on the other roots.
- `roots/default.nix` loads every root from `inputs`. `flake.nix` returns `roots.flake.vars.outputs`.
- `rhizome.nix` owns the `rhizome` output: `rhizome.roots`, and each `rhizome.eval` as `rhizome.evaluations`.

### `pkgs/`

- What the lab pins for itself: packages nixpkgs lacks, and images pinned by digest.
- Read as `platform.pkgs.custom`, built against the stable set.
- Each is a directory: `default.nix`, a `manifest.json` holding the pin, and an `update.sh` that moves it.

### `terraform/`

- Manages services outside Nix's control using OpenTofu (`tofu`).
- Today that is Grafana's folders and dashboards.
- No duplication: Shared concerns live in Nix. It reads one JSON file, built from `packages.terraform`.
- Credentials come from `TF_VAR_*` env vars (see `.env.example`).

## Style

### General

- Prefer `foo.bar` over `fooBar`, falling back to `foo-bar` when pragmatic. Rule also applies to Rhizome's nesting guidance.
- Naming: boring and intuitive is better than clever. Reviewers should be able to intuit purpose.
- Newlines between multi-line statements.
- `nixfmt`'s behavior wins if guidance conflicts.
- Files earn a directory when their self-contained logic spreads across 2+ files. Example: tests.

### NixOS

- Avoid `options` in modules. Prefer Rhizome.

### Rhizome

- Always `let inherit` references to other modules. Example: `foo.unit`, not `platform.foo.unit`.
- Always alias `self` to the same module name seen by others. Example: `let dns = self`.
- Convention: `let t = types`.
- Prefer `vars.*` and `lib.*` over private `let` helpers/constants.
- Don't repeat a type if it refers to another unit's type. Example: `host.name.type`, not `t.str`.
- Nesting can improve code clarity and intuition. Example: if `git.settings` maps to NixOS, it adopts the same naming and structure.
- Unit and VM tests are co-located with the feature being tested.
- Facts/collections belong in the file that reads it.

## Concepts

### Datacenter

- A collection of nodes configured together. Example: the flake's `nixosConfigurations`.
- May export facts/collections to other services. Example: agenix, terraform.
- May have multiple datacenters. Today there is only one instance: `roots/nova`.

### Stack

- Describes a role adopted by a host.
- Reasonably self-contained. A stack could move to another host with minimal edits.
- Hosts provide minimal inputs to a stack if it truly depends on host specifics. Example: hardware.
- Stacks may only work on some hosts if specific hardware is required.
- Stacks only exist for datacenters, not platforms.

### Hosts and Devices

- Hosts are managed by Nix. They are members of a datacenter.
- Devices are not managed by Nix. Example: an esp32 on the LAN.
- Devices are only declared if they serve a purpose.

## Testing

### Unit Tests

- Powered by `nix-unit`, grouped by filename.
- Run with `just test-unit [file_path]`. Omitting the arg runs all of them.
- Files matching `{name}.test.nix` under `roots/` load automatically, except for `vm.test.nix`.
- Receives `lib`, `rhizome`, its `root`, and `platform` under `roots/nova/`.
- Co-locate unit tests with the file they test and a symmetric name.
- Useful for standalone Nix functions with significant complexity (rare).

### VM Tests

- Declared by the module being tested: `(test.vm ./vm.test.nix)`.
- Collected and declared by the flake. `nix flake check` runs them all.
- Check name is the test directory. Example: `roots/platform/services/dhcp`.
- Tests are registered when they are included in the tree. Unreferenced tests are not registered.
- The file is not a unit file: it is a function of `lib`, `pkgs`, `rhizome`, `host` and `root` returning `tree` and `script`.
- One test per directory. A unit that is a single file becomes a directory to hold its test.

## Tools

- Format: `just fmt`. Always run before committing.
- Eval: `nix eval '.#nixosConfigurations.<host>.config...'`
- Build: `just build [--host <host>]`
- Deploy: `just deploy <test|switch> [--host <host>]`. Without `--host`, every host at once.
- Tofu: `just terraform <plan|apply>`.
- Update: `just update` for flake inputs and `pkgs/`. `just packages update` for `pkgs/` alone.
- Secrets: `just secrets -e <file>` edits one, `just secrets -r` re-encrypts all. The admin runs `unlock` first.
- SSH: **Nushell**, the default shell on each host.
- `doggo`: instead of `dig`.

### Deployment

- See nixpkgs/repo git revision a lab runs with `lab version`.
- Use `test` activations unless given approval to `switch`.
- SSH happens through the tailnet. SSH is also bound to the LAN IPv4 for redundancy.
- The tailnet is the lab's own: Headscale, on the host with the tailnet stack. Its policy is compiled from `vpn.server.grant`, and a host joins with a key of its own (see `platform.services.vpn`).
- A bad change to that host can take the tailnet down for every host that restarts. Reach hosts by `<name>.host.nova.selfhosted.city` from the LAN to recover.
- The host with the router stack manages internet access. A bad change can take it down. Use rollback timers for dangerous changes:
  ```sh
  ssh root@rpi4-001 "bash -c 'systemd-run --on-active=10m --unit=deploy-rollback systemctl reboot'"
  just deploy test --host rpi4-001
  ssh root@rpi4-001 "bash -c 'systemctl stop deploy-rollback.timer'"
  ```
