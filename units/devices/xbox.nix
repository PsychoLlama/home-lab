# The Xbox. It gets a fixed address so the router can forward Xbox Live's
# ports to it.
_:

{
  address = "10.0.2.250";

  # Belongs to one network adapter. Switching between wired and wireless
  # means changing this, and nothing else.
  mac = "C4:CB:76:F1:58:EC";

  # Opened for multiplayer on Xbox Live.
  ports = {
    tcp = [ 3074 ];
    udp = [
      3074
      3075
      88
      500
      3544
      4500
    ];
  };
}
