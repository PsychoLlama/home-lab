# Reads Headscale's nodes, and `$expected` as the lab declared them.

# Every way the nodes differ from what was declared, in words.
def findings($expected):
  . as $nodes
  | [
      ($nodes[]
        | select((.tags | length) != 1)
        | "\(.given_name) has the tags \(.tags), not one of its own"),

      ($nodes[]
        | select(.tags | length == 1)
        | select(.tags[0] as $tag | $expected.tags | index($tag) | not)
        | "\(.given_name) is \(.tags[0]), which nothing declares"),

      ($nodes
        | group_by(.tags)[]
        | select(length > 1)
        | "\(map(.given_name) | join(" and ")) are both \(.[0].tags[0]): one of them is stale"),

      ($expected.tags[]
        | select(. as $tag | $nodes | any(.tags == [$tag]) | not)
        | "\(.) has not joined"),

      ($nodes[]
        | select(.tags == [$expected.resolver.tag])
        | select(.ip_addresses | index($expected.resolver.address) | not)
        | "\(.given_name) answers for the lab's names at \(.ip_addresses[0]), not \($expected.resolver.address)"),

      ($nodes[]
        | select((.approved_routes // []) != [])
        | select(.tags[0] as $tag | $expected.exits | index($tag) | not)
        | "\(.given_name) has routes approved, and is no way out")
    ];
