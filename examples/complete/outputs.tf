output "azure_target_dns_servers" {
  description = "Map of inbound endpoint name to what target_dns_servers takes in a forwarding rule of an Azure DNS Private Resolver."
  value       = module.route53_resolver.azure_target_dns_servers
}

output "dnssec_config_ids" {
  description = "Map of vpc_configs label to the id of its DNSSEC validation."
  value       = module.route53_resolver.dnssec_config_ids
}

output "endpoint_ids" {
  description = "Map of endpoint name to id."
  value       = module.route53_resolver.endpoint_ids
}

output "endpoint_ip_addresses" {
  description = "Map of endpoint name to its IPv4 addresses."
  value       = module.route53_resolver.endpoint_ip_addresses
}

output "query_log_config_ids" {
  description = "Map of query logging configuration name to id."
  value       = module.route53_resolver.query_log_config_ids
}

output "rule_association_ids" {
  description = "Map of `<rule>/<label>` to the id of the rule's association with that VPC."
  value       = module.route53_resolver.rule_association_ids
}

output "rule_ids" {
  description = "Map of rule name to id."
  value       = module.route53_resolver.rule_ids
}
