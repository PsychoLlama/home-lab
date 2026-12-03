# Addresses: the arithmetic of an address and a prefix length, and who in
# the datacenter keeps which.
#
# A network keeps its lowest host numbers out of DHCP's pools. A machine
# takes one with `static-ip` and configures it itself. A device takes one
# with `device`, and DHCP holds it for the device's MAC address. Either
# way the number is claimed, and no two claims may meet.
{
  lib,
  types,
  host,
  root,
  self,
  define,
  ...
}:

let
  t = types;
  network = self;
  inherit (root) datacenter test;
  inherit (root.services) dns;
  inherit (host) nixos;
  inherit (network.lib) v4;

  /**
    Two raised to a non-negative power. Stands in for a bit shift, which Nix
    lacks.

    # Type

    ```
    pow2 :: Int -> Int
    ```
  */
  pow2 = n: if n == 0 then 1 else 2 * pow2 (n - 1);

  /**
    Split `str` on `separator`, expecting exactly `count` parts.

    # Inputs

    `name`
    : What the parts are, for error messages.

    # Type

    ```
    splitExactly :: { name :: String, separator :: String, count :: Int } -> String -> [String]
    ```
  */
  splitExactly =
    {
      name,
      separator,
      count,
    }:
    str:

    let
      parts = lib.splitString separator str;
      found = lib.length parts;
    in

    lib.throwIfNot (found == count)
      "expected ${toString count} ${name} separated by '${separator}', found ${toString found} in '${str}'"
      parts;

  /**
    Parse a bounded decimal number. Rejects signs, whitespace, and leading
    zeros.

    # Inputs

    `name`
    : What the number is, for error messages.

    `max`
    : Largest accepted value (inclusive).

    # Type

    ```
    parseDecimal :: { name :: String, max :: Int } -> String -> Int
    ```
  */
  parseDecimal =
    { name, max }:
    str:

    let
      isDecimal = lib.match "0|[1-9][0-9]*" str != null;

      # Checking length first keeps absurdly long input from overflowing.
      inRange = lib.stringLength str <= lib.stringLength (toString max) && lib.toInt str <= max;
    in

    lib.throwIfNot isDecimal "invalid ${name} '${str}': expected a decimal number without leading zeros"
      (lib.throwIfNot inRange "${name} ${str} is out of range (0-${toString max})" (lib.toInt str));

  /**
    Parse a dotted-quad IPv4 address into a 32-bit integer.

    # Type

    ```
    parseAddress :: String -> Int
    ```
  */
  parseAddress =
    str:
    lib.pipe str [
      (splitExactly {
        name = "octets";
        separator = ".";
        count = 4;
      })
      (map (parseDecimal {
        name = "octet";
        max = 255;
      }))
      (lib.foldl' (acc: octet: acc * 256 + octet) 0)
    ];

  /**
    Parse a prefix length, the part after the slash.

    # Type

    ```
    parsePrefixLength :: String -> Int
    ```
  */
  parsePrefixLength = parseDecimal {
    name = "prefix length";
    max = 32;
  };

  /**
    Format a 32-bit integer as a dotted-quad IPv4 address.

    # Type

    ```
    formatAddress :: Int -> String
    ```
  */
  formatAddress =
    int:
    lib.concatMapStringsSep "." (shift: toString (lib.bitAnd 255 (int / pow2 shift))) [
      24
      16
      8
      0
    ];

  /**
    Parse CIDR notation into an address and prefix length.

    # Type

    ```
    parseCidr :: String -> { address :: Int, prefix-length :: Int }
    ```
  */
  parseCidr =
    str:

    let
      parts = splitExactly {
        name = "parts";
        separator = "/";
        count = 2;
      } str;

      parsed = {
        address = parseAddress (lib.elemAt parts 0);
        prefix-length = parsePrefixLength (lib.elemAt parts 1);
      };
    in

    # Validate every field now. Left lazy, reading one field would skip
    # validating the others, and errors would surface outside `parse`'s
    # error context.
    lib.deepSeq parsed parsed;

  /**
    Derive the subnet an address belongs to.

    # Type

    ```
    describeSubnet :: { address :: Int, prefix-length :: Int } -> Subnet
    ```
  */
  describeSubnet =
    { address, prefix-length }:

    let
      hostMask = pow2 (32 - prefix-length) - 1;
      subnetMask = lib.bitXor (pow2 32 - 1) hostMask;
      network = lib.bitAnd address subnetMask;
    in

    {
      subnet = {
        cidr = "${formatAddress network}/${toString prefix-length}";
        mask = formatAddress subnetMask;
        inherit prefix-length;
      };

      addresses = {
        host = formatAddress address;
        network = formatAddress network;
        broadcast = formatAddress (lib.bitOr network hostMask);
      };
    };

  /**
    Parse an IPv4 address with a prefix length, like `10.0.1.1/24`, and
    describe the subnet around it.

    The address is four decimal octets (0-255) separated by dots, and the
    prefix length is a decimal number (0-32) after a slash. Both are
    required. Leading zeros, whitespace, and netmask-style prefixes
    (`/255.255.255.0`) are rejected. The address may have host bits set;
    they're kept in `addresses.host` and cleared everywhere else.

    Throws on malformed input.

    # Example

    ```nix
    parseV4 "10.0.1.1/24"
    => {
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
    }
    ```

    # Type

    ```
    parseV4 :: String -> Subnet

    Subnet :: {
      subnet :: { cidr :: String, mask :: String, prefix-length :: Int },
      addresses :: { host :: String, network :: String, broadcast :: String },
    }
    ```
  */
  parseV4 =
    cidr:
    lib.addErrorContext "while parsing IPv4 CIDR '${cidr}'" (
      lib.pipe cidr [
        parseCidr
        describeSubnet
      ]
    );

  /**
    An address in a CIDR's subnet, counted from the network address.

    # Example

    ```nix
    hostV4 "10.0.1.1/24" 250
    => "10.0.1.250"
    ```

    # Type

    ```
    hostV4 :: String -> Int -> String
    ```
  */
  hostV4 =
    cidr: number:
    let
      parsed = parseCidr cidr;
      size = pow2 (32 - parsed.prefix-length);
      network = parsed.address - lib.mod parsed.address size;
    in
    lib.throwIfNot (number >= 0 && number < size) "host ${toString number} is outside '${cidr}'" (
      formatAddress (network + number)
    );

  /**
    Where an address is in a CIDR's subnet, counted from the network
    address. The opposite of `hostV4`.

    # Example

    ```nix
    numberV4 "10.0.1.1/24" "10.0.1.250"
    => 250
    ```

    # Type

    ```
    numberV4 :: String -> String -> Int
    ```
  */
  numberV4 =
    cidr: address:
    let
      parsed = parseCidr cidr;
      size = pow2 (32 - parsed.prefix-length);
      number = parseAddress address - (parsed.address - lib.mod parsed.address size);
    in
    lib.throwIfNot (number >= 0 && number < size) "address ${address} is outside '${cidr}'" number;

  /**
    The claims that share what `key` reads from them, as an error message
    for each group. A claim without one (`key` gives null) shares nothing.

    # Type

    ```
    shared :: String -> (Claim -> String?) -> [{ file :: Path?, value :: Claim }] -> [String]
    ```
  */
  shared =
    what: key: entries:
    lib.pipe entries [
      (lib.filter (entry: key entry.value != null))
      (lib.groupBy (entry: key entry.value))
      (lib.filterAttrs (_: claimants: lib.length claimants > 1))
      (lib.mapAttrsToList (
        value: claimants:
        "${what} ${value} is claimed by ${
          lib.concatMapStringsSep " and " (
            entry: if entry.file == null then "<unknown>" else toString entry.file
          ) claimants
        }"
      ))
    ];
in

{
  # IPv4 address of the machine's primary network interface, for one
  # that keeps one.
  address = define.fact {
    scope = host.scope;
    type = t.str;
    allow-unread = true;
  };

  # MAC address of the machine's primary network interface. It is how
  # the machine is known where its addresses are not: over IPv6.
  mac = define.fact {
    scope = host.scope;
    type = t.str;
    allow-unread = true;
  };

  # The machine's primary network interface: `end0`.
  interface = define.fact {
    scope = host.scope;
    type = t.str;
  };

  # The network the machine's primary interface is on, by name.
  primary = define.fact {
    scope = host.scope;
    type = t.str;
  };

  # A host number of a network, kept for one machine or device. Readers
  # are given every claim, or an error when two of them meet: at a
  # number, a name or a MAC address.
  claim = define.collection {
    scope = datacenter.scope;

    type = network.vars.claim-type;
    combine = network.lib.claims;
  };

  # What a claim says.
  vars.claim-type = {
    # The network, by name.
    network = network.primary.type;

    # Counted from the network address: 10 of `10.0.1.1/24` is
    # `10.0.1.10`.
    host = t.int;

    # What it is called in DNS, for one that is called anything.
    name = t.optional host.name.type;

    # Whom DHCP gives the address to. Null for a machine that
    # configures it itself.
    mac = t.optional network.mac.type;
  };

  lib = {
    v4 = {
      parse = parseV4;
      host = hostV4;
      number = numberV4;

      # What `parse` returns.
      type = {
        subnet = {
          # Without host bits: `10.0.1.0/24`.
          cidr = t.str;
          mask = t.str;
          prefix-length = t.int;
        };

        addresses = {
          # The address the CIDR was written with.
          host = t.str;
          network = t.str;
          broadcast = t.str;
        };
      };
    };

    /**
      The address a claim is to, among a datacenter's networks. Throws
      when the network is unknown, when the number is outside what the
      network keeps out of its pools, and when it is the gateway's.

      # Example

      ```nix
      address networks { network = "iot"; host = 11; }
      => "10.0.2.11"
      ```

      # Type

      ```
      address :: { [String] :: Network } -> { network :: String, host :: Int, ... } -> String
      ```
    */
    address =
      networks: claim:
      let
        found =
          networks.${claim.network}
            or (throw "network: `${claim.network}` is not a network in this datacenter");

        number = toString claim.host;
        address = v4.host found.subnet.cidr claim.host;
      in
      lib.throwIfNot (claim.host >= 1 && claim.host < found.static)
        "network: host ${number} of `${claim.network}` is not static: it keeps 1-${toString (found.static - 1)}"
        (
          lib.throwIf (
            address == found.gateway
          ) "network: host ${number} of `${claim.network}` is its gateway" address
        );

    /**
      Every claim stated, from the entries of `claim`. Throws when two
      are to the same number of a network, the same name, or the same
      MAC address, naming the files that stated them.

      # Type

      ```
      claims :: [{ file :: Path?, value :: Claim }] -> [Claim]
      ```
    */
    claims =
      entries:
      let
        conflicts =
          shared "host" (claim: "${toString claim.host} of `${claim.network}`") entries
          ++ shared "name" (claim: claim.name) entries
          ++ shared "MAC address" (claim: lib.mapNullable lib.toLower claim.mac) entries;
      in
      lib.throwIf (conflicts != [ ]) "network: ${lib.concatStringsSep "; " conflicts}" (
        map (entry: entry.value) entries
      );
  };

  # The machine keeps a host number of its primary network: it is
  # claimed, and it is the machine's address and its name in DNS.
  assigned = define.component (input: {
    type = network.vars.claim-type.host;

    uses = {
      inherit (host) name;
      inherit (network) primary;
      inherit (datacenter) networks host-domain;
    };

    provides =
      {
        name,
        primary,
        networks,
        host-domain,
      }:
      let
        claim = {
          network = primary;
          host = input;
          inherit name;
        };

        address = network.lib.address networks claim;
      in
      [
        (network.claim claim)
        (network.address address)

        (dns.record {
          zone = host-domain;
          type = "A";
          inherit name;
          value = address;
        })
      ];
  });

  # The machine's address, on its primary interface. Nothing is asked of
  # DHCP, so the machine keeps its place on the network while the router
  # is away.
  configured = define.component {
    uses = {
      inherit (network) address interface primary;
      inherit (datacenter) networks;
      nameservers = dns.nameserver;
    };

    provides =
      {
        address,
        interface,
        primary,
        networks,
        nameservers,
      }:
      let
        on = networks.${primary};
      in
      [
        (test.vm ./vm.test.nix)

        (nixos.module {
          networking = {
            useDHCP = false;
            inherit nameservers;

            interfaces.${interface}.ipv4.addresses = [
              {
                inherit address;
                prefixLength = on.subnet.prefix-length;
              }
            ];

            defaultGateway = {
              address = on.gateway;
              inherit interface;
            };
          };

          # IPv6 is still what the gateway advertises, and it was the DHCP
          # client that listened. The kernel does now, and has to be told
          # to on a machine that forwards packets itself.
          boot.kernel.sysctl."net.ipv6.conf.${interface}.accept_ra" = 2;
        })
      ];
  };

  # A static address for the machine: a host number of its primary
  # network, which it configures itself.
  static-ip = define.group (input: {
    type = network.vars.claim-type.host;

    includes = [
      (network.assigned input)
      network.configured
    ];
  });

  # The machine is the gateway of its primary network. The address is the
  # one the network's CIDR was written with, and whatever routes the
  # network configures it.
  gateway-ip = define.component {
    uses = {
      inherit (host) name;
      inherit (network) primary;
      inherit (datacenter) networks host-domain;
    };

    provides =
      {
        name,
        primary,
        networks,
        host-domain,
      }:
      let
        address = networks.${primary}.gateway;
      in
      [
        (network.address address)

        (dns.record {
          zone = host-domain;
          type = "A";
          inherit name;
          value = address;
        })
      ];
  };

  # Something Nix does not manage keeps a host number of a network: DHCP
  # gives the address to its MAC address and to nobody else. Named, it is
  # in DNS beside the datacenter's machines.
  device = define.component (input: {
    type = network.vars.claim-type // {
      mac = network.mac.type;
    };

    uses = { inherit (datacenter) networks host-domain; };

    provides =
      { networks, host-domain }:
      [
        (network.claim input)

        (lib.optional (input.name != null) (
          dns.record {
            zone = host-domain;
            type = "A";
            inherit (input) name;
            value = network.lib.address networks input;
          }
        ))
      ];
  });
}
