locals {
  # Each dashboard is a file, in a directory named for its folder. Those
  # beside the directories are in no folder.
  dashboards = {
    for name in fileset("${path.module}/dashboards", "**/*.json") : trimsuffix(name, ".json") => {
      folder = dirname(name) == "." ? null : dirname(name)
      json   = file("${path.module}/dashboards/${name}")
    }
  }

  folders = toset(compact([for dashboard in local.dashboards : dashboard.folder]))
}

resource "grafana_folder" "folder" {
  for_each = local.folders
  title    = title(each.key)
}

resource "grafana_dashboard" "dashboard" {
  for_each    = local.dashboards
  folder      = each.value.folder == null ? null : grafana_folder.folder[each.value.folder].uid
  config_json = each.value.json
}
