{ rhizome, ... }:

rec {
  # Every machine in the lab. What one host offers, another may use.
  fleet = rhizome.level "fleet" { within = rhizome.root; };

  host = rhizome.level "host" { within = fleet; };
}
