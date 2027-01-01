policytest {
  targets = ["route53_resolver.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "aws_route53_resolver_endpoint" "module_defaults" {
  attrs = {
    ip_address = [{ subnet_id = "subnet-0123456789abcdef0" }, { subnet_id = "subnet-0123456789abcdef1" }]
    tags       = { Name = "rslvr-out-ldo-euw2-prd-001" }
  }
}

resource "aws_route53_resolver_endpoint" "three_addresses" {
  attrs = {
    ip_address = [{ subnet_id = "subnet-0123456789abcdef0" }, { subnet_id = "subnet-0123456789abcdef1" }, { subnet_id = "subnet-0123456789abcdef2" }]
    tags       = { Name = "rslvr-out-ldo-euw2-prd-001" }
  }
}

resource "aws_route53_resolver_endpoint" "one_address" {
  expect_failure = true
  attrs = {
    ip_address = [{ subnet_id = "subnet-0123456789abcdef0" }]
    tags       = { Name = "rslvr-out-ldo-euw2-prd-001" }
  }
}

resource "aws_route53_resolver_endpoint" "no_addresses" {
  expect_failure = true
  attrs = {
    ip_address = []
    tags       = { Name = "rslvr-out-ldo-euw2-prd-001" }
  }
}

resource "aws_route53_resolver_endpoint" "addresses_null" {
  expect_failure = true
  attrs = {
    ip_address = null
    tags       = { Name = "rslvr-out-ldo-euw2-prd-001" }
  }
}

resource "aws_route53_resolver_endpoint" "no_tags" {
  expect_failure = true
  attrs = {
    ip_address = [{ subnet_id = "subnet-0123456789abcdef0" }, { subnet_id = "subnet-0123456789abcdef1" }]
    tags       = null
  }
}

resource "aws_route53_resolver_endpoint" "no_name_among_the_tags" {
  expect_failure = true
  attrs = {
    ip_address = [{ subnet_id = "subnet-0123456789abcdef0" }, { subnet_id = "subnet-0123456789abcdef1" }]
    tags       = { Environment = "prd" }
  }
}

resource "aws_route53_resolver_endpoint" "empty_name" {
  expect_failure = true
  attrs = {
    ip_address = [{ subnet_id = "subnet-0123456789abcdef0" }, { subnet_id = "subnet-0123456789abcdef1" }]
    tags       = { Name = "" }
  }
}

# What the module builds when only the required inputs are given.
resource "aws_route53_resolver_rule" "module_defaults" {
  attrs = {
    rule_type = "FORWARD"
    target_ip = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
  }
}

resource "aws_route53_resolver_rule" "system_rule_without_a_target" {
  attrs = {
    rule_type = "SYSTEM"
    target_ip = []
  }
}

resource "aws_route53_resolver_rule" "forward_rule_without_a_target" {
  expect_failure = true
  attrs = {
    rule_type = "FORWARD"
    target_ip = []
  }
}

resource "aws_route53_resolver_rule" "forward_rule_target_null" {
  expect_failure = true
  attrs = {
    rule_type = "FORWARD"
    target_ip = null
  }
}
