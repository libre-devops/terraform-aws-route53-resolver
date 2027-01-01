# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated. They are the place to enforce module-wide consistency.

# The module does nothing without at least one of these.
check "has_resolver_resources" {
  assert {
    condition     = length(var.resolver_endpoints) + length(var.resolver_rules) + length(var.query_log_configs) + length(var.vpc_configs) > 0
    error_message = "No resolver_endpoints, resolver_rules, query_log_configs or vpc_configs were supplied, so this module creates nothing."
  }
}

# Every endpoint has two addresses or more, but they may share a subnet.
check "endpoints_span_two_subnets" {
  assert {
    condition     = alltrue([for endpoint in values(var.resolver_endpoints) : length(distinct([for address in values(endpoint.ip_addresses) : address.subnet_id])) != 1])
    error_message = "An endpoint has all its addresses in one subnet, so it goes when that Availability Zone does. Put one in a subnet in a second zone."
  }
}

check "forward_rules_have_two_targets" {
  assert {
    condition     = alltrue([for rule in values(var.resolver_rules) : rule.rule_type != "FORWARD" || length(rule.target_ips) != 1])
    error_message = "A FORWARD rule has one DNS server in target_ips, so its names stop resolving when that server does. Add a second."
  }
}

check "dnssec_validation_is_on" {
  assert {
    condition     = alltrue([for config in values(var.vpc_configs) : config.dnssec_validation])
    error_message = "A VPC in vpc_configs has dnssec_validation = false, so a forged answer for a signed public name is taken as it comes."
  }
}
