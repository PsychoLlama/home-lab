# Prints what differs between Headscale's nodes and `$expected`: nothing,
# when nothing does.

include "audit";

findings($expected[0])[]
