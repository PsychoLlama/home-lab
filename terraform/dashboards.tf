locals {
  # Dashboards are written in Nix, under `roots/nova/dashboards`. Each
  # arrives here as the JSON Grafana stores, with the folder it goes in:
  # `Nova`, or `Nova/Services` for one inside another.
  boards = local.config.boards

  # Every folder a board names, and the one each of those is inside.
  folders = toset(flatten([
    for board in local.boards : [board.folder, dirname(board.folder)] if board.folder != null
  ]))
}

# A resource can't refer to itself, so a folder inside another is a
# resource of its own. Two levels are all there are.
resource "grafana_folder" "folder" {
  for_each = toset([for folder in local.folders : folder if dirname(folder) == "." && folder != "."])
  title    = each.key
}

resource "grafana_folder" "subfolder" {
  for_each          = toset([for folder in local.folders : folder if dirname(folder) != "."])
  title             = basename(each.key)
  parent_folder_uid = grafana_folder.folder[dirname(each.key)].uid
}

resource "grafana_dashboard" "dashboard" {
  for_each    = local.boards
  folder      = each.value.folder == null ? null : merge(grafana_folder.folder, grafana_folder.subfolder)[each.value.folder].uid
  config_json = jsonencode(each.value.json)
}

# What Grafana opens to.
resource "grafana_organization_preferences" "preferences" {
  home_dashboard_uid = grafana_dashboard.dashboard["hosts"].uid
}
