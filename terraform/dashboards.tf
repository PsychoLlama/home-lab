locals {
  # Dashboards are written in Nix, under `roots/dashboards`. Each arrives
  # here as the JSON Grafana stores, with the folder it goes in, by title.
  boards = local.config.boards

  # Every folder a board names.
  folders = toset([for board in local.boards : board.folder if board.folder != null])
}

resource "grafana_folder" "folder" {
  for_each = local.folders
  title    = each.key
}

resource "grafana_dashboard" "dashboard" {
  for_each    = local.boards
  folder      = each.value.folder == null ? null : grafana_folder.folder[each.value.folder].uid
  config_json = jsonencode(each.value.json)
}

# What Grafana opens to.
resource "grafana_organization_preferences" "preferences" {
  home_dashboard_uid = grafana_dashboard.dashboard["main"].uid
}
