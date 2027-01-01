# Route 53 VPC Resolver keyed by name: endpoints that take and send DNS queries over a private network,
# rules that say which names go where, query logs, and the DNS settings of each VPC.

locals {
  # Keyed "<rule>/<label>", so the keys are known at plan while the VPC ids may not be.
  rule_associations = merge([
    for name, rule in var.resolver_rules : {
      for label, vpc_id in rule.vpc_ids : "${name}/${label}" => { rule = name, vpc_id = vpc_id, timeouts = rule.timeouts }
    }
  ]...)

  query_log_config_associations = merge([
    for name, config in var.query_log_configs : {
      for label, vpc_id in config.vpc_ids : "${name}/${label}" => { config = name, vpc_id = vpc_id }
    }
  ]...)

  endpoint_ip_addresses = {
    for name, endpoint in aws_route53_resolver_endpoint.this : name => sort(compact([for address in endpoint.ip_address : address.ip]))
  }
}

resource "aws_route53_resolver_endpoint" "this" {
  for_each = var.resolver_endpoints

  region = var.region
  tags   = merge(var.tags, { Name = each.key }, each.value.tags)

  name               = each.key
  direction          = each.value.direction
  security_group_ids = each.value.security_group_ids

  protocols              = each.value.protocols
  resolver_endpoint_type = each.value.resolver_endpoint_type

  # false is sent too, because taking the argument away leaves the metrics on. An inbound endpoint has no
  # targets to measure.
  rni_enhanced_metrics_enabled       = each.value.rni_enhanced_metrics_enabled
  target_name_server_metrics_enabled = each.value.direction == "OUTBOUND" ? each.value.target_name_server_metrics_enabled : null

  dynamic "ip_address" {
    for_each = each.value.ip_addresses

    content {
      subnet_id = ip_address.value.subnet_id
      ip        = ip_address.value.ip
      ipv6      = ip_address.value.ipv6
    }
  }

  timeouts {
    create = each.value.timeouts.create
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }

  # AWS does not delete an outbound endpoint that has rules. The new one comes first, so that the rules
  # can move to it before the old one goes.
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_resolver_rule" "this" {
  for_each = var.resolver_rules

  region = var.region
  tags   = merge(var.tags, { Name = each.key }, each.value.tags)

  name        = each.key
  domain_name = each.value.domain_name
  rule_type   = each.value.rule_type

  resolver_endpoint_id = each.value.resolver_endpoint != null ? aws_route53_resolver_endpoint.this[each.value.resolver_endpoint].id : each.value.resolver_endpoint_id

  dynamic "target_ip" {
    for_each = each.value.target_ips

    content {
      ip       = target_ip.value.ip
      ipv6     = target_ip.value.ipv6
      port     = target_ip.value.port != null ? target_ip.value.port : target_ip.value.protocol == "DoH" ? 443 : 53
      protocol = target_ip.value.protocol
    }
  }

  timeouts {
    create = each.value.timeouts.create
    update = each.value.timeouts.update
    delete = each.value.timeouts.delete
  }
}

resource "aws_route53_resolver_rule_association" "this" {
  for_each = local.rule_associations

  region = var.region

  name             = each.value.rule
  resolver_rule_id = aws_route53_resolver_rule.this[each.value.rule].id
  vpc_id           = each.value.vpc_id

  timeouts {
    create = each.value.timeouts.create
    delete = each.value.timeouts.delete
  }
}

resource "aws_route53_resolver_query_log_config" "this" {
  for_each = var.query_log_configs

  region = var.region
  tags   = merge(var.tags, { Name = each.key }, each.value.tags)

  name            = each.key
  destination_arn = each.value.destination_arn
}

resource "aws_route53_resolver_query_log_config_association" "this" {
  for_each = local.query_log_config_associations

  region = var.region

  resolver_query_log_config_id = aws_route53_resolver_query_log_config.this[each.value.config].id
  resource_id                  = each.value.vpc_id
}

resource "aws_route53_resolver_config" "this" {
  for_each = { for label, config in var.vpc_configs : label => config if config.autodefined_reverse != null }

  region = var.region

  resource_id              = each.value.vpc_id
  autodefined_reverse_flag = each.value.autodefined_reverse
}

resource "aws_route53_resolver_dnssec_config" "this" {
  for_each = { for label, config in var.vpc_configs : label => config if config.dnssec_validation }

  region = var.region

  resource_id = each.value.vpc_id
}
