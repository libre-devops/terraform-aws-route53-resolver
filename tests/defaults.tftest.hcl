# Plan-time tests for the module. The aws provider is mocked, so no credentials and no cloud calls
# are needed:
#   terraform init -backend=false && terraform test

mock_provider "aws" {
  # Ids and ARNs in the right format, for the call that takes everything by reference.
  mock_resource "aws_vpc" {
    defaults = {
      id = "vpc-0123456789abcdef0"
    }
  }

  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0123456789abcdef0"
    }
  }

  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:eu-west-2:111122223333:log-group:dns-queries"
    }
  }

  mock_resource "aws_route53_resolver_endpoint" {
    defaults = {
      id = "rslvr-out-0123456789abcdef0"
    }
  }
}

variables {
  resolver_endpoints = {
    "rslvr-out-ldo-euw2-tst-001" = {
      direction          = "OUTBOUND"
      security_group_ids = ["sg-0123456789abcdef0"]
      ip_addresses = {
        a = { subnet_id = "subnet-0123456789abcdef0" }
        b = { subnet_id = "subnet-0123456789abcdef1" }
      }
    }
  }

  resolver_rules = {
    "corp" = {
      domain_name       = "corp.example.com"
      resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
      target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      vpc_ids           = { main = "vpc-0123456789abcdef0" }
    }
  }
}

# What the module builds from the required inputs only.
run "endpoint_defaults" {
  command = plan

  assert {
    condition     = aws_route53_resolver_endpoint.this["rslvr-out-ldo-euw2-tst-001"].name == "rslvr-out-ldo-euw2-tst-001" && aws_route53_resolver_endpoint.this["rslvr-out-ldo-euw2-tst-001"].tags == tomap({ Name = "rslvr-out-ldo-euw2-tst-001" })
    error_message = "The key should be the endpoint's name and its Name tag."
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["rslvr-out-ldo-euw2-tst-001"].direction == "OUTBOUND" && aws_route53_resolver_endpoint.this["rslvr-out-ldo-euw2-tst-001"].security_group_ids == toset(["sg-0123456789abcdef0"])
    error_message = "The endpoint should have the direction and the security group it was given."
  }

  assert {
    condition     = toset([for address in aws_route53_resolver_endpoint.this["rslvr-out-ldo-euw2-tst-001"].ip_address : address.subnet_id]) == toset(["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"])
    error_message = "The endpoint should have an address in each subnet it was given."
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["rslvr-out-ldo-euw2-tst-001"].rni_enhanced_metrics_enabled == false && aws_route53_resolver_endpoint.this["rslvr-out-ldo-euw2-tst-001"].target_name_server_metrics_enabled == false
    error_message = "The metrics that are charged should be off, and said to be off."
  }

  assert {
    condition     = length(aws_route53_resolver_query_log_config.this) + length(aws_route53_resolver_config.this) + length(aws_route53_resolver_dnssec_config.this) == 0
    error_message = "No VPC should be touched unless it is listed."
  }

  assert {
    condition     = length(output.azure_target_dns_servers) == 0
    error_message = "An outbound endpoint takes no queries, so it should not be a DNS server for Azure."
  }
}

run "rule_defaults" {
  command = plan

  assert {
    condition     = aws_route53_resolver_rule.this["corp"].name == "corp" && aws_route53_resolver_rule.this["corp"].tags == tomap({ Name = "corp" })
    error_message = "The key should be the rule's name and its Name tag."
  }

  assert {
    condition     = aws_route53_resolver_rule.this["corp"].rule_type == "FORWARD" && aws_route53_resolver_rule.this["corp"].domain_name == "corp.example.com"
    error_message = "A rule should forward the queries for its domain unless told otherwise."
  }

  assert {
    condition     = toset([for target in aws_route53_resolver_rule.this["corp"].target_ip : "${target.ip} ${target.port} ${target.protocol}"]) == toset(["10.100.0.4 53 Do53", "10.100.0.5 53 Do53"])
    error_message = "The targets should be asked over plain DNS on port 53."
  }

  assert {
    condition     = toset(keys(aws_route53_resolver_rule_association.this)) == toset(["corp/main"]) && aws_route53_resolver_rule_association.this["corp/main"].vpc_id == "vpc-0123456789abcdef0" && aws_route53_resolver_rule_association.this["corp/main"].name == "corp"
    error_message = "The rule should be associated with the VPC, under the rule's name."
  }
}

run "region_and_tags_pass_through" {
  command = plan

  variables {
    region = "eu-west-1"
    tags   = { Environment = "tst", Owner = "platform" }

    resolver_endpoints = {
      "rslvr-in-ldo-euw1-tst-001" = {
        direction          = "INBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
        tags               = { Owner = "network" }
      }
    }
    resolver_rules = {
      "aws" = { domain_name = "aws.corp.example.com", rule_type = "SYSTEM", vpc_ids = { main = "vpc-0123456789abcdef0" }, tags = { Owner = "network" } }
    }
    query_log_configs = {
      "dns-queries" = { destination_arn = "arn:aws:s3:::dns-queries", vpc_ids = { main = "vpc-0123456789abcdef0" }, tags = { Owner = "security" } }
    }
    vpc_configs = {
      main = { vpc_id = "vpc-0123456789abcdef0", autodefined_reverse = "ENABLE" }
    }
  }

  assert {
    condition = alltrue([
      for region in [
        aws_route53_resolver_endpoint.this["rslvr-in-ldo-euw1-tst-001"].region,
        aws_route53_resolver_rule.this["aws"].region,
        aws_route53_resolver_rule_association.this["aws/main"].region,
        aws_route53_resolver_query_log_config.this["dns-queries"].region,
        aws_route53_resolver_query_log_config_association.this["dns-queries/main"].region,
        aws_route53_resolver_config.this["main"].region,
        aws_route53_resolver_dnssec_config.this["main"].region,
      ] : region == "eu-west-1"
    ])
    error_message = "Every resource should be in the region given."
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["rslvr-in-ldo-euw1-tst-001"].tags == tomap({ Name = "rslvr-in-ldo-euw1-tst-001", Environment = "tst", Owner = "network" })
    error_message = "An endpoint's own tags should win over the module's."
  }

  assert {
    condition     = aws_route53_resolver_rule.this["aws"].tags == tomap({ Name = "aws", Environment = "tst", Owner = "network" })
    error_message = "A rule's own tags should win over the module's."
  }

  assert {
    condition     = aws_route53_resolver_query_log_config.this["dns-queries"].tags == tomap({ Name = "dns-queries", Environment = "tst", Owner = "security" })
    error_message = "A query logging configuration's own tags should win over the module's."
  }
}

run "endpoint_settings_pass_through" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "inbound" = {
        direction                    = "INBOUND"
        security_group_ids           = ["sg-0123456789abcdef0", "sg-0123456789abcdef1"]
        protocols                    = ["Do53", "DoH-FIPS"]
        resolver_endpoint_type       = "DUALSTACK"
        rni_enhanced_metrics_enabled = true
        timeouts                     = { create = "15m", update = "16m", delete = "17m" }
        ip_addresses = {
          a = { subnet_id = "subnet-0123456789abcdef0", ip = "10.0.0.10", ipv6 = "2001:db8::10" }
          b = { subnet_id = "subnet-0123456789abcdef1", ip = "10.0.1.10", ipv6 = "2001:db8:0:1::10" }
        }
      }
      "outbound" = {
        direction                          = "OUTBOUND"
        security_group_ids                 = ["sg-0123456789abcdef0"]
        protocols                          = ["Do53", "DoH"]
        target_name_server_metrics_enabled = true
        ip_addresses                       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
      "delegation" = {
        direction          = "INBOUND_DELEGATION"
        security_group_ids = ["sg-0123456789abcdef0"]
        protocols          = ["Do53"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0", ip = "10.0.0.20" }, b = { subnet_id = "subnet-0123456789abcdef1", ip = "10.0.1.20" } }
      }
    }
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["inbound"].protocols == toset(["Do53", "DoH-FIPS"]) && aws_route53_resolver_endpoint.this["outbound"].protocols == toset(["Do53", "DoH"])
    error_message = "The protocols should pass through."
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["inbound"].resolver_endpoint_type == "DUALSTACK" && length(aws_route53_resolver_endpoint.this["inbound"].security_group_ids) == 2
    error_message = "The endpoint type and every security group should pass through."
  }

  assert {
    condition     = toset([for address in aws_route53_resolver_endpoint.this["inbound"].ip_address : "${address.subnet_id} ${address.ip} ${address.ipv6}"]) == toset(["subnet-0123456789abcdef0 10.0.0.10 2001:db8::10", "subnet-0123456789abcdef1 10.0.1.10 2001:db8:0:1::10"])
    error_message = "Each address should be the one given, in its subnet."
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["inbound"].rni_enhanced_metrics_enabled == true && aws_route53_resolver_endpoint.this["outbound"].target_name_server_metrics_enabled == true
    error_message = "Each kind of metrics should turn on."
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["inbound"].timeouts.create == "15m" && aws_route53_resolver_endpoint.this["inbound"].timeouts.update == "16m" && aws_route53_resolver_endpoint.this["inbound"].timeouts.delete == "17m"
    error_message = "The timeouts should pass through."
  }

  assert {
    condition     = output.endpoint_ip_addresses["inbound"] == tolist(["10.0.0.10", "10.0.1.10"])
    error_message = "Addresses that were given should be known at plan, in order."
  }

  assert {
    condition     = toset(keys(output.azure_target_dns_servers)) == toset(["inbound"])
    error_message = "Only the endpoint that answers queries should be a DNS server for Azure."
  }

  assert {
    condition     = jsonencode(output.azure_target_dns_servers["inbound"]) == jsonencode([{ ip_address = "10.0.0.10", port = 53 }, { ip_address = "10.0.1.10", port = 53 }])
    error_message = "Each address should have port 53, in the shape an Azure forwarding rule takes."
  }
}

# The mocked provider answers true for whatever is not sent, and the test looks for that answer.
run "target_metrics_are_not_sent_for_an_endpoint_without_targets" {
  command = plan

  override_resource {
    target          = aws_route53_resolver_endpoint.this
    override_during = plan
    values          = { target_name_server_metrics_enabled = true }
  }

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      for direction in ["INBOUND", "INBOUND_DELEGATION", "OUTBOUND"] : lower(direction) => {
        direction          = direction
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["inbound"].target_name_server_metrics_enabled == true && aws_route53_resolver_endpoint.this["inbound_delegation"].target_name_server_metrics_enabled == true
    error_message = "Target metrics should be left out for an endpoint without targets."
  }

  assert {
    condition     = aws_route53_resolver_endpoint.this["outbound"].target_name_server_metrics_enabled == false
    error_message = "Target metrics should be turned off for an outbound endpoint."
  }
}

run "rule_settings_pass_through" {
  command = plan

  variables {
    resolver_rules = {
      "one-host" = {
        domain_name          = "abc.uksouth-1.ingest.monitor.azure.com"
        resolver_endpoint_id = "rslvr-out-0123456789abcdef1"
        target_ips           = [{ ip = "10.100.0.4", port = 5353 }, { ip = "10.100.0.5", protocol = "DoH" }, { ip = "10.100.0.6", protocol = "DoH", port = 8443 }]
        timeouts             = { create = "15m", update = "16m", delete = "17m" }
        vpc_ids              = { hub = "vpc-0123456789abcdef0", spoke = "vpc-0123456789abcdef1" }
      }
      "ipv6" = {
        domain_name       = "example.org"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ipv6 = "2001:db8::4" }, { ipv6 = "2001:db8::5" }]
      }
      "aws" = {
        domain_name = "aws.corp.example.com"
        rule_type   = "SYSTEM"
        vpc_ids     = { hub = "vpc-0123456789abcdef0" }
      }
    }
  }

  assert {
    condition     = aws_route53_resolver_rule.this["one-host"].resolver_endpoint_id == "rslvr-out-0123456789abcdef1"
    error_message = "A rule should take an endpoint made elsewhere."
  }

  assert {
    condition     = toset([for target in aws_route53_resolver_rule.this["one-host"].target_ip : "${target.ip} ${target.port} ${target.protocol}"]) == toset(["10.100.0.4 5353 Do53", "10.100.0.5 443 DoH", "10.100.0.6 8443 DoH"])
    error_message = "The port should be the one given, or 443 for DNS over HTTPS."
  }

  assert {
    condition     = toset([for target in aws_route53_resolver_rule.this["ipv6"].target_ip : target.ipv6]) == toset(["2001:db8::4", "2001:db8::5"])
    error_message = "IPv6 targets should pass through."
  }

  assert {
    condition     = aws_route53_resolver_rule.this["aws"].rule_type == "SYSTEM" && aws_route53_resolver_rule.this["aws"].resolver_endpoint_id == null && length(aws_route53_resolver_rule.this["aws"].target_ip) == 0
    error_message = "A SYSTEM rule should have no endpoint and no targets."
  }

  assert {
    condition     = toset(keys(aws_route53_resolver_rule_association.this)) == toset(["one-host/hub", "one-host/spoke", "aws/hub"]) && aws_route53_resolver_rule_association.this["one-host/spoke"].vpc_id == "vpc-0123456789abcdef1"
    error_message = "A rule should have one association for each VPC, and none when it has no VPC."
  }

  assert {
    condition     = aws_route53_resolver_rule.this["one-host"].timeouts.create == "15m" && aws_route53_resolver_rule.this["one-host"].timeouts.update == "16m" && aws_route53_resolver_rule.this["one-host"].timeouts.delete == "17m"
    error_message = "The timeouts of a rule should pass through."
  }

  assert {
    condition     = aws_route53_resolver_rule_association.this["one-host/hub"].timeouts.create == "15m" && aws_route53_resolver_rule_association.this["one-host/hub"].timeouts.delete == "17m"
    error_message = "The timeouts of a rule should serve its associations too."
  }
}

run "query_logging" {
  command = plan

  variables {
    query_log_configs = {
      "to-a-log-group" = {
        destination_arn = "arn:aws:logs:eu-west-2:111122223333:log-group:dns-queries"
        vpc_ids         = { hub = "vpc-0123456789abcdef0", spoke = "vpc-0123456789abcdef1" }
      }
      "to-a-bucket" = { destination_arn = "arn:aws:s3:::dns-queries" }
    }
  }

  assert {
    condition     = aws_route53_resolver_query_log_config.this["to-a-log-group"].name == "to-a-log-group" && aws_route53_resolver_query_log_config.this["to-a-log-group"].destination_arn == "arn:aws:logs:eu-west-2:111122223333:log-group:dns-queries"
    error_message = "A query logging configuration should have its key as its name, and its destination."
  }

  assert {
    condition     = toset(keys(aws_route53_resolver_query_log_config_association.this)) == toset(["to-a-log-group/hub", "to-a-log-group/spoke"]) && aws_route53_resolver_query_log_config_association.this["to-a-log-group/spoke"].resource_id == "vpc-0123456789abcdef1"
    error_message = "A query logging configuration should have one association for each VPC."
  }
}

run "vpc_settings" {
  command = plan

  variables {
    vpc_configs = {
      hub   = { vpc_id = "vpc-0123456789abcdef0" }
      spoke = { vpc_id = "vpc-0123456789abcdef1", autodefined_reverse = "DISABLE" }
    }
  }

  assert {
    condition     = toset(keys(aws_route53_resolver_dnssec_config.this)) == toset(["hub", "spoke"]) && aws_route53_resolver_dnssec_config.this["hub"].resource_id == "vpc-0123456789abcdef0"
    error_message = "DNSSEC validation should be on for every VPC in vpc_configs."
  }

  assert {
    condition     = toset(keys(aws_route53_resolver_config.this)) == toset(["spoke"]) && aws_route53_resolver_config.this["spoke"].resource_id == "vpc-0123456789abcdef1" && aws_route53_resolver_config.this["spoke"].autodefined_reverse_flag == "DISABLE"
    error_message = "The reverse lookup rules of a VPC should be left alone unless autodefined_reverse is given."
  }
}

# Applied with the mocked provider: none of the references is known when the plan is made.
run "references_known_only_after_apply" {
  command = apply

  module {
    source = "./tests/by_reference"
  }

  override_resource {
    target = aws_subnet.a
    values = { id = "subnet-0123456789abcdef0" }
  }

  override_resource {
    target = aws_subnet.b
    values = { id = "subnet-0123456789abcdef1" }
  }

  override_resource {
    target = module.shared_endpoint.aws_route53_resolver_endpoint.this
    values = {
      id         = "rslvr-out-0123456789abcdef0"
      ip_address = { ip = "10.0.0.10" }
    }
  }

  assert {
    condition     = output.route53_resolver.resolver_endpoints["rslvr-in-ldo-euw2-tst-001"].security_group_ids == toset(["sg-0123456789abcdef0"]) && toset([for address in output.route53_resolver.resolver_endpoints["rslvr-in-ldo-euw2-tst-001"].ip_address : address.subnet_id]) == toset(["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"])
    error_message = "An endpoint should take subnets and a security group made in the same run."
  }

  assert {
    condition     = output.route53_resolver.resolver_rules["corp"].resolver_endpoint_id == output.shared_endpoint_id
    error_message = "A rule should take an endpoint made in the same run."
  }

  assert {
    condition     = length(output.route53_resolver.azure_target_dns_servers["rslvr-in-ldo-euw2-tst-001"]) == 2 && alltrue([for server in output.route53_resolver.azure_target_dns_servers["rslvr-in-ldo-euw2-tst-001"] : server.port == 53])
    error_message = "The addresses that AWS chose should be DNS servers for Azure once they are known."
  }

  assert {
    condition     = toset(keys(output.route53_resolver.rule_association_ids)) == toset(["corp/main"]) && toset(keys(output.route53_resolver.dnssec_config_ids)) == toset(["main"])
    error_message = "A rule and the DNS settings should take a VPC made in the same run."
  }

  assert {
    condition     = toset(keys(output.route53_resolver.query_log_config_ids)) == toset(["dns-queries"])
    error_message = "Query logging should take a log group made in the same run."
  }
}

run "warns_when_there_is_nothing_to_create" {
  command = plan

  variables {
    resolver_endpoints = {}
    resolver_rules     = {}
  }

  expect_failures = [check.has_resolver_resources]
}

run "warns_when_an_endpoint_is_in_one_subnet" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0", ip = "10.0.0.10" }, b = { subnet_id = "subnet-0123456789abcdef0", ip = "10.0.0.11" } }
      }
    }
  }

  expect_failures = [check.endpoints_span_two_subnets]
}

run "warns_when_a_rule_has_one_target" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }]
      }
    }
  }

  expect_failures = [check.forward_rules_have_two_targets]
}

run "warns_when_dnssec_validation_is_off" {
  command = plan

  variables {
    vpc_configs = {
      hub   = { vpc_id = "vpc-0123456789abcdef0" }
      spoke = { vpc_id = "vpc-0123456789abcdef1", dnssec_validation = false }
    }
  }

  expect_failures = [check.dnssec_validation_is_on]
}

run "refuses_an_endpoint_name_with_a_dot" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr.out" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_endpoint_name_of_digits_only" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_unknown_direction" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "BOTH"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_endpoint_without_a_security_group" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = []
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_a_malformed_security_group_id" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["secgrp-dns"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_endpoint_with_one_address" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_endpoint_with_eleven_addresses" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { for number in range(11) : "address-${number}" => { subnet_id = "subnet-0123456789abcdef0", ip = "10.0.0.${number + 10}" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_a_malformed_subnet_id" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "private-b" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_address_that_is_a_range" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0", ip = "10.0.0.0/28" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_ipv4_address_in_ipv6" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0", ipv6 = "10.0.0.10" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_two_addresses_in_a_subnet_without_an_ip" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef0" } }
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_unknown_protocol" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
        protocols          = ["DoT"]
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_no_protocols" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
        protocols          = []
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_doh_and_doh_fips_together" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "INBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
        protocols          = ["DoH", "DoH-FIPS"]
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_doh_fips_on_an_outbound_endpoint" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "OUTBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
        protocols          = ["DoH-FIPS"]
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_doh_on_a_delegation_endpoint" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction          = "INBOUND_DELEGATION"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
        protocols          = ["DoH"]
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_an_unknown_endpoint_type" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction              = "OUTBOUND"
        security_group_ids     = ["sg-0123456789abcdef0"]
        ip_addresses           = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
        resolver_endpoint_type = "ipv4"
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_target_metrics_on_an_inbound_endpoint" {
  command = plan

  variables {
    resolver_rules = {}
    resolver_endpoints = {
      "rslvr-out-ldo-euw2-tst-001" = {
        direction                          = "INBOUND"
        security_group_ids                 = ["sg-0123456789abcdef0"]
        ip_addresses                       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
        target_name_server_metrics_enabled = true
      }
    }
  }

  expect_failures = [var.resolver_endpoints]
}

run "refuses_a_rule_name_with_a_dot" {
  command = plan

  variables {
    resolver_rules = {
      "corp.example.com" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_rule_name_of_digits_only" {
  command = plan

  variables {
    resolver_rules = {
      "001" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_an_empty_domain_name" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = ""
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_domain_name_over_256_characters" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = join(".", [for number in range(52) : "abcd"])
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_an_unknown_rule_type" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name = "corp.example.com"
        rule_type   = "RECURSIVE"
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_forward_rule_without_an_endpoint" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name = "corp.example.com"
        target_ips  = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_forward_rule_with_two_endpoints" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name          = "corp.example.com"
        resolver_endpoint    = "rslvr-out-ldo-euw2-tst-001"
        resolver_endpoint_id = "rslvr-out-0123456789abcdef0"
        target_ips           = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_forward_rule_without_a_target" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_system_rule_with_an_endpoint" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        rule_type         = "SYSTEM"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_system_rule_with_an_endpoint_id" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name          = "corp.example.com"
        rule_type            = "SYSTEM"
        resolver_endpoint_id = "rslvr-out-0123456789abcdef0"
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_system_rule_with_a_target" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name = "corp.example.com"
        rule_type   = "SYSTEM"
        target_ips  = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_rule_on_an_endpoint_that_is_not_there" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-002"
        target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_rule_on_an_inbound_endpoint" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-in-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
    resolver_endpoints = {
      "rslvr-in-ldo-euw2-tst-001" = {
        direction          = "INBOUND"
        security_group_ids = ["sg-0123456789abcdef0"]
        ip_addresses       = { a = { subnet_id = "subnet-0123456789abcdef0" }, b = { subnet_id = "subnet-0123456789abcdef1" } }
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_the_id_of_an_inbound_endpoint" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name          = "corp.example.com"
        resolver_endpoint_id = "rslvr-in-0123456789abcdef0"
        target_ips           = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_target_without_an_address" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }, { port = 53 }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_target_with_two_addresses" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4", ipv6 = "2001:db8::4" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_ipv4_and_ipv6_targets_in_one_rule" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }, { ipv6 = "2001:db8::4" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_target_that_is_a_name" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "dns.corp.example.com" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_an_ipv4_target_in_ipv6" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ipv6 = "10.100.0.4" }, { ipv6 = "2001:db8::4" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_port_zero" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4", port = 0 }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_port_over_65535" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4", port = 65536 }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_target_protocol_that_is_inbound_only" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4", protocol = "DoH-FIPS" }, { ip = "10.100.0.5" }]
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_malformed_vpc_id_on_a_rule" {
  command = plan

  variables {
    resolver_rules = {
      "corp" = {
        domain_name       = "corp.example.com"
        resolver_endpoint = "rslvr-out-ldo-euw2-tst-001"
        target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
        vpc_ids           = { main = "vpc-main" }
      }
    }
  }

  expect_failures = [var.resolver_rules]
}

run "refuses_a_query_log_name_with_a_slash" {
  command = plan

  variables {
    query_log_configs = {
      "dns/queries" = { destination_arn = "arn:aws:logs:eu-west-2:111122223333:log-group:dns-queries" }
    }
  }

  expect_failures = [var.query_log_configs]
}

run "refuses_a_query_log_name_of_digits_only" {
  command = plan

  variables {
    query_log_configs = {
      "001" = { destination_arn = "arn:aws:logs:eu-west-2:111122223333:log-group:dns-queries" }
    }
  }

  expect_failures = [var.query_log_configs]
}

run "refuses_a_destination_that_is_not_an_arn" {
  command = plan

  variables {
    query_log_configs = {
      "dns-queries" = { destination_arn = "dns-queries" }
    }
  }

  expect_failures = [var.query_log_configs]
}

run "refuses_a_malformed_vpc_id_for_query_logging" {
  command = plan

  variables {
    query_log_configs = {
      "dns-queries" = { destination_arn = "arn:aws:logs:eu-west-2:111122223333:log-group:dns-queries", vpc_ids = { main = "vpc-main" } }
    }
  }

  expect_failures = [var.query_log_configs]
}

run "refuses_a_malformed_vpc_id_in_vpc_configs" {
  command = plan

  variables {
    vpc_configs = {
      main = { vpc_id = "vpc-main" }
    }
  }

  expect_failures = [var.vpc_configs]
}

run "refuses_a_vpc_that_is_listed_twice" {
  command = plan

  variables {
    vpc_configs = {
      hub  = { vpc_id = "vpc-0123456789abcdef0" }
      main = { vpc_id = "vpc-0123456789abcdef0", dnssec_validation = true }
    }
  }

  expect_failures = [var.vpc_configs]
}

run "refuses_an_unknown_reverse_lookup_setting" {
  command = plan

  variables {
    vpc_configs = {
      main = { vpc_id = "vpc-0123456789abcdef0", autodefined_reverse = "USE_LOCAL_RESOURCE_SETTING" }
    }
  }

  expect_failures = [var.vpc_configs]
}
