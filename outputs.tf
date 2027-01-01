output "azure_target_dns_servers" {
  description = "Map of INBOUND endpoint name to its IPv4 addresses, each with port 53: what target_dns_servers takes in a forwarding rule of an Azure DNS Private Resolver. Known after apply unless each address was given. The endpoint has to have Do53 among its protocols, as it has by default."
  value = {
    for name, endpoint in var.resolver_endpoints : name => [
      for address in local.endpoint_ip_addresses[name] : { ip_address = address, port = 53 }
    ] if endpoint.direction == "INBOUND"
  }
}

output "dnssec_config_ids" {
  description = "Map of vpc_configs label to the id of its DNSSEC validation, for the VPCs that have it on."
  value       = { for label, config in aws_route53_resolver_dnssec_config.this : label => config.id }
}

output "endpoint_arns" {
  description = "Map of endpoint name to ARN."
  value       = { for name, endpoint in aws_route53_resolver_endpoint.this : name => endpoint.arn }
}

output "endpoint_ids" {
  description = "Map of endpoint name to id: what resolver_endpoint_id takes in a rule made elsewhere."
  value       = { for name, endpoint in aws_route53_resolver_endpoint.this : name => endpoint.id }
}

output "endpoint_ip_addresses" {
  description = "Map of endpoint name to its IPv4 addresses: where the DNS servers of your network send queries for an inbound endpoint, and where queries come from for an outbound one."
  value       = local.endpoint_ip_addresses
}

output "query_log_config_arns" {
  description = "Map of query logging configuration name to ARN."
  value       = { for name, config in aws_route53_resolver_query_log_config.this : name => config.arn }
}

output "query_log_config_ids" {
  description = "Map of query logging configuration name to id."
  value       = { for name, config in aws_route53_resolver_query_log_config.this : name => config.id }
}

output "resolver_endpoints" {
  description = "Map of endpoint name to the full endpoint resource."
  value       = aws_route53_resolver_endpoint.this
}

output "resolver_rules" {
  description = "Map of rule name to the full rule resource."
  value       = aws_route53_resolver_rule.this
}

output "rule_arns" {
  description = "Map of rule name to ARN: what AWS RAM shares with other accounts."
  value       = { for name, rule in aws_route53_resolver_rule.this : name => rule.arn }
}

output "rule_association_ids" {
  description = "Map of `<rule>/<label>` to the id of the rule's association with that VPC."
  value       = { for key, association in aws_route53_resolver_rule_association.this : key => association.id }
}

output "rule_ids" {
  description = "Map of rule name to id: what another account associates with its VPCs once the rule is shared with it."
  value       = { for name, rule in aws_route53_resolver_rule.this : name => rule.id }
}
