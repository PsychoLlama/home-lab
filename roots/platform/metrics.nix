{
  lib,
  types,
  host,
  root,
  define,
  ...
}:

let
  t = types;
  inherit (root) datacenter;
in

{
  # Somewhere metrics are served. The machine it is on scrapes it and sends
  # what it finds, and monitoring reads these to know what to expect.
  scrape = define.collection {
    scope = datacenter.scope;

    type = {
      # The scrape job this belongs to.
      job = t.str;

      # What serves it. Its machine scrapes it, on itself.
      host = host.name.type;
      port = t.int;

      # The path metrics are served at.
      path = t.default t.str "/metrics";

      # Where to reach it, for what can't send for itself: a device. The
      # machine that scrapes for others fetches it from here.
      address = t.optional t.str;

      # How often to scrape, when the usual is too often: `30s`.
      interval = t.optional t.str;

      # The secret holding the bearer token it wants, by the name it is
      # decrypted under on the machine that scrapes.
      token = t.optional t.str;

      # Keep what the job reports for good, as files, after monitoring has
      # forgotten it.
      archive = t.default t.bool false;
    };
  };

  # Something worth interrupting me for. Whoever serves the metrics knows
  # what they look like when things go wrong, so it says so here.
  alert = define.collection {
    scope = datacenter.scope;

    type = {
      name = t.str;

      # PromQL. Each series it returns is something wrong.
      expr = t.str;

      # How long it must stay wrong before anyone is told.
      "for" = t.default t.str "5m";

      # What the notification says. `{{ $labels.instance }}` and
      # `{{ $value }}` are filled in from the series.
      summary = t.str;

      # Something that happened, not something wrong. It is said when it
      # happens, and nothing is said when it is over.
      event = t.default t.bool false;
    };

    # A unit on several machines states its alerts on each.
    combine = entries: lib.unique (map (entry: entry.value) entries);
  };
}
