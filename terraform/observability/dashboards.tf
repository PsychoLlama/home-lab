locals {
  # Dashboards are written in Nix, under `roots/nova/dashboards`. Each
  # arrives here as the JSON Grafana stores, with the folder it goes in.
  boards = local.config.dashboards.boards

  folders = toset([for board in local.boards : board.folder])
}

resource "grafana_folder" "folder" {
  for_each = local.folders
  title    = each.key
}

resource "grafana_dashboard" "dashboard" {
  for_each    = local.boards
  folder      = grafana_folder.folder[each.value.folder].uid
  config_json = jsonencode(each.value.json)
}
