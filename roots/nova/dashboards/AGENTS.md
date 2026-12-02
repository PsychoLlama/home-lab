# Developing

- Built on DSLs from `platform.dashboards.lib`.
- File structure mirrors Grafana folders by convention: `dashboards/nova/services/dns.nix` states `folder = "Nova/Services"`.
- Dashboards are named for the role, not the implementation: `dns.nix`, not `coredns.nix`.

# Prototyping

- Changes made through UI/MCP/API/etc drift. The next deploy overwrites it.
- Prototyping is fine, but DSLs must be the final source of truth.

# Deploying

- Dashboards are managed by OpenTofu. Changes do not require a NixOS deploy.
- Apply changes: `just terraform <plan|apply> observability`.
