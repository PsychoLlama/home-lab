# Reads Headscale's nodes, and `$expected` as the lab declared them. Prints
# who is on the tailnet and how much of it differs, as Prometheus metrics.

include "audit";

def labels: "name=\"\(.given_name)\",tag=\"\(.tags | join(","))\",address=\"\(.ip_addresses[0])\"";

"# HELP vpn_node_online Whether a machine on the tailnet is connected to its server.",
"# TYPE vpn_node_online gauge",
(.[] | "vpn_node_online{\(labels)} \(if .online then 1 else 0 end)"),
"# HELP vpn_node_last_seen_timestamp_seconds When the server last heard from a machine.",
"# TYPE vpn_node_last_seen_timestamp_seconds gauge",
(.[] | "vpn_node_last_seen_timestamp_seconds{\(labels)} \(.last_seen.seconds // 0)"),
"# HELP vpn_node_created_timestamp_seconds When a machine joined.",
"# TYPE vpn_node_created_timestamp_seconds gauge",
(.[] | "vpn_node_created_timestamp_seconds{\(labels)} \(.created_at.seconds // 0)"),
"# HELP vpn_audit_findings How many ways the tailnet differs from what was declared.",
"# TYPE vpn_audit_findings gauge",
"vpn_audit_findings \(findings($expected[0]) | length)"
