locals {
  # Every machine carries a tag of its own name. The proxy reaches each
  # backend on the machine it runs on, and nowhere else.
  ingress_grants = [
    for route in concat(values(local.config.ingress.private), values(local.config.ingress.public)) : {
      src = ["tag:ingress"]
      dst = ["tag:${route.backend.host}"]
      ip  = [tostring(route.backend.port)]
    }
  ]

  # monitoring.grants is a map of machine -> list of ports
  monitoring_grants = [
    for host, ports in local.config.monitoring.grants : {
      src = ["tag:monitoring"]
      dst = ["tag:${host}"]
      ip  = [for port in ports : tostring(port)]
    }
  ]

  static_grants = [
    # Home Assistant -> ingress for ntfy-sh alerts
    {
      src = ["tag:home-automation"]
      dst = ["tag:ingress"]
      ip  = ["443"]
    },

    # Monitoring -> ingress for ntfy-sh alerts
    {
      src = ["tag:monitoring"]
      dst = ["tag:ingress"]
      ip  = ["443"]
    },

    # Every machine in the lab -> wherever logs are kept
    {
      src = ["tag:lab"]
      dst = ["tag:logs"]
      ip  = ["9428"]
    },

    # Devices managed outside the home lab.
    {
      src = ["tag:laptop"]
      dst = ["*"]
      ip  = ["*"]
    },

    {
      src = ["tag:mobile"]
      dst = ["tag:ingress"]
      ip  = ["80", "443"]
    },

    # Syncthing: allow mobile devices to sync with laptops and NAS
    {
      src = ["tag:mobile"]
      dst = ["tag:laptop", "tag:nas"]
      ip  = ["22000"]
    },

    # All devices can use the router's DNS server for split horizon DNS
    {
      src = ["*"]
      dst = ["tag:router"]
      ip  = ["53"]
    },

    # Laptops and mobile devices can use exit nodes for internet access
    {
      src = ["tag:laptop", "tag:mobile"]
      dst = ["autogroup:internet"]
      via = ["tag:exit-node"]
      ip  = ["*"]
    },
  ]

  acl = {
    tagOwners = { for tag in local.all_tags : "tag:${tag}" => ["autogroup:admin", "tag:${tag}"] }

    grants = concat(local.ingress_grants, local.monitoring_grants, local.static_grants)

    ssh = [
      {
        action = "accept"
        src    = ["tag:laptop"]
        dst    = ["tag:lab"]
        users  = ["root"]
      },
    ]
  }
}

resource "tailscale_acl" "primary" {
  acl = jsonencode(local.acl)
}

# Look up each VPN-enabled device by hostname
data "tailscale_device" "nodes" {
  for_each = local.config.vpn.nodes
  hostname = each.key
}

# Capture each device's current Tailscale ID so that replace_triggered_by has
# a managed resource to compare against. Data-source attributes can't be
# referenced from replace_triggered_by directly.
resource "terraform_data" "node_device_id" {
  for_each = local.config.vpn.nodes
  input    = data.tailscale_device.nodes[each.key].id
}

# Apply tags to each device via Terraform (instead of --advertise-tags)
# depends_on ACL because tags must exist in tagOwners before assignment.
resource "tailscale_device_tags" "nodes" {
  for_each   = local.config.vpn.nodes
  device_id  = data.tailscale_device.nodes[each.key].id
  tags       = [for t in concat(each.value.tags, ["lab", local.config.lab.datacenter]) : "tag:${t}"]
  depends_on = [tailscale_acl.primary]

  # If a node re-registers (e.g. crash wiped tailscaled.state), the hostname
  # lookup returns a new device_id. Force replacement so tags re-apply to the
  # live device instead of leaving the resource bound to a dead 404'ing ID.
  lifecycle {
    replace_triggered_by = [terraform_data.node_device_id[each.key]]
  }
}

# Split horizon DNS: forward private names to the router's CoreDNS.
#
# Scoped to the names CoreDNS is authoritative for, not the whole domain.
# Delegating `selfhosted.city` wholesale would shadow public records for
# anything in the zone that isn't hosted in the lab. Tailscale matches by
# suffix, so a zone here still covers all of its subdomains.
resource "tailscale_dns_split_nameservers" "private_services" {
  for_each = toset(local.config.router.dns.authoritative)

  domain      = each.value
  nameservers = [data.tailscale_device.nodes[local.config.router.hostName].addresses[0]]
}
