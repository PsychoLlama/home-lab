locals {
  # Dashboards still kept as the JSON Grafana exported. Each is a file, in
  # a directory named for its folder. Those beside the directories are in
  # no folder.
  exported = {
    for name in fileset("${path.module}/dashboards", "**/*.json") : trimsuffix(name, ".json") => {
      folder = dirname(name) == "." ? null : title(dirname(name))
      json   = file("${path.module}/dashboards/${name}")
    }
  }

  # Dashboards written in Nix, beside what they watch.
  boards = {
    for name, board in local.config.dashboards.boards : name => {
      folder = board.folder
      json   = jsonencode(board.json)
    }
  }

  dashboards = merge(local.exported, local.boards)

  folders = toset(compact([for dashboard in local.dashboards : dashboard.folder]))
}

resource "grafana_folder" "folder" {
  for_each = local.folders
  title    = each.key
}

resource "grafana_dashboard" "dashboard" {
  for_each    = local.dashboards
  folder      = each.value.folder == null ? null : grafana_folder.folder[each.value.folder].uid
  config_json = each.value.json
}
