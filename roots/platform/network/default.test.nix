{ root, ... }:

let
  inherit (root.network.lib) address claims;
  inherit (root.network.lib.v4) host number parse;

  # A network that keeps 1-99, with its gateway at 1.
  networks.lan = {
    subnet.cidr = "10.0.1.0/24";
    gateway = "10.0.1.1";
    static = 100;
  };

  claim = file: value: {
    inherit file;

    value = {
      network = "lan";
      name = null;
      mac = null;
    }
    // value;
  };
in

{
  /**
    The shape every other case is an edge of, and the one the datacenter
    actually uses: an address that is the gateway, and a /24 around it.
  */
  testParsesGatewayNetwork = {
    expr = parse "10.0.1.1/24";

    expected = {
      subnet = {
        cidr = "10.0.1.0/24";
        mask = "255.255.255.0";
        prefix-length = 24;
      };

      addresses = {
        host = "10.0.1.1";
        network = "10.0.1.0";
        broadcast = "10.0.1.255";
      };
    };
  };

  /**
    The address keeps its host bits - it is the interface, not the network.
    Only `addresses.host` carries them; the rest describe the subnet.
  */
  testKeepsHostBits = {
    expr = parse "10.0.0.37/24";

    expected = {
      subnet = {
        cidr = "10.0.0.0/24";
        mask = "255.255.255.0";
        prefix-length = 24;
      };

      addresses = {
        host = "10.0.0.37";
        network = "10.0.0.0";
        broadcast = "10.0.0.255";
      };
    };
  };

  # A mask that doesn't land on an octet boundary.
  testParsesUnalignedPrefix = {
    expr = parse "172.16.5.4/12";

    expected = {
      subnet = {
        cidr = "172.16.0.0/12";
        mask = "255.240.0.0";
        prefix-length = 12;
      };

      addresses = {
        host = "172.16.5.4";
        network = "172.16.0.0";
        broadcast = "172.31.255.255";
      };
    };
  };

  # A /32 is its own network and its own broadcast address.
  testParsesSingleHost = {
    expr = parse "10.0.0.1/32";

    expected = {
      subnet = {
        cidr = "10.0.0.1/32";
        mask = "255.255.255.255";
        prefix-length = 32;
      };

      addresses = {
        host = "10.0.0.1";
        network = "10.0.0.1";
        broadcast = "10.0.0.1";
      };
    };
  };

  /**
    A /31 point-to-point link has no room for a broadcast address, and the
    upper of its two addresses is reported as one anyway.
  */
  testParsesPointToPointLink = {
    expr = parse "10.0.0.1/31";

    expected = {
      subnet = {
        cidr = "10.0.0.0/31";
        mask = "255.255.255.254";
        prefix-length = 31;
      };

      addresses = {
        host = "10.0.0.1";
        network = "10.0.0.0";
        broadcast = "10.0.0.1";
      };
    };
  };

  # A /0 spans the entire address space.
  testParsesDefaultRoute = {
    expr = parse "0.0.0.0/0";

    expected = {
      subnet = {
        cidr = "0.0.0.0/0";
        mask = "0.0.0.0";
        prefix-length = 0;
      };

      addresses = {
        host = "0.0.0.0";
        network = "0.0.0.0";
        broadcast = "255.255.255.255";
      };
    };
  };

  # Anything unparseable is rejected rather than guessed at.
  testRejectsMalformedAddress = {
    expr = parse "192.168.1.1/33";

    expectedError = {
      type = "ThrownError";
      msg = "prefix length 33 is out of range";
    };
  };

  # Reading one field still validates the whole input.
  testRejectsMalformedPrefixWhenReadingAddress = {
    expr = (parse "192.168.1.1/33").addresses.host;

    expectedError = {
      type = "ThrownError";
      msg = "prefix length 33 is out of range";
    };
  };

  # Hosts are counted from the network address, whatever the CIDR's own.
  testCountsHostsFromTheNetwork = {
    expr = host "10.0.1.1/24" 250;
    expected = "10.0.1.250";
  };

  testCountsHostsAcrossOctets = {
    expr = host "10.0.4.9/22" 300;
    expected = "10.0.5.44";
  };

  testRejectsHostOutsideTheSubnet = {
    expr = host "10.0.1.1/24" 256;

    expectedError = {
      type = "ThrownError";
      msg = "host 256 is outside '10.0.1.1/24'";
    };
  };

  # The way back from an address to where it is in its subnet.
  testNumbersAnAddress = {
    expr = number "10.0.4.9/22" "10.0.5.44";
    expected = 300;
  };

  testRejectsNumberOfAnAddressOutsideTheSubnet = {
    expr = number "10.0.1.1/24" "10.0.2.1";

    expectedError = {
      type = "ThrownError";
      msg = "address 10.0.2.1 is outside '10.0.1.1/24'";
    };
  };

  testClaimsAnAddressByNumber = {
    expr = address networks {
      network = "lan";
      host = 99;
    };

    expected = "10.0.1.99";
  };

  # DHCP leases from here up, and would lease this one to somebody else.
  testRejectsClaimAmongThePools = {
    expr = address networks {
      network = "lan";
      host = 100;
    };

    expectedError = {
      type = "ThrownError";
      msg = "host 100 of `lan` is not static: it keeps 1-99";
    };
  };

  # The network address is nobody's.
  testRejectsClaimToTheNetworkAddress = {
    expr = address networks {
      network = "lan";
      host = 0;
    };

    expectedError = {
      type = "ThrownError";
      msg = "host 0 of `lan` is not static";
    };
  };

  testRejectsClaimToTheGateway = {
    expr = address networks {
      network = "lan";
      host = 1;
    };

    expectedError = {
      type = "ThrownError";
      msg = "host 1 of `lan` is its gateway";
    };
  };

  testRejectsClaimToAnUnknownNetwork = {
    expr = address networks {
      network = "wan";
      host = 2;
    };

    expectedError = {
      type = "ThrownError";
      msg = "`wan` is not a network in this datacenter";
    };
  };

  # The same number of another network is another address.
  testKeepsClaimsThatDoNotMeet = {
    expr = map (claim: claim.host) (claims [
      (claim ./a.nix { host = 2; })
      (claim ./b.nix { host = 3; })

      (claim ./c.nix {
        network = "far";
        host = 2;
      })
    ]);

    expected = [
      2
      3
      2
    ];
  };

  testRejectsTwoClaimsToOneNumber = {
    expr = claims [
      (claim ./a.nix { host = 2; })
      (claim ./b.nix { host = 2; })
    ];

    expectedError = {
      type = "ThrownError";
      msg = "host 2 of `lan` is claimed by .*/a.nix and .*/b.nix";
    };
  };

  testRejectsTwoClaimsToOneName = {
    expr = claims [
      (claim ./a.nix {
        host = 2;
        name = "web";
      })

      (claim ./b.nix {
        host = 3;
        name = "web";
      })
    ];

    expectedError = {
      type = "ThrownError";
      msg = "name web is claimed by";
    };
  };

  # However it was written: DHCP tells no case apart.
  testRejectsTwoClaimsToOneMacAddress = {
    expr = claims [
      (claim ./a.nix {
        host = 2;
        mac = "AA:BB:CC:00:00:01";
      })

      (claim ./b.nix {
        host = 3;
        mac = "aa:bb:cc:00:00:01";
      })
    ];

    expectedError = {
      type = "ThrownError";
      msg = "MAC address aa:bb:cc:00:00:01 is claimed by";
    };
  };
}
