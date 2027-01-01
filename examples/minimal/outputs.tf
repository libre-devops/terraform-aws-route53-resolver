output "endpoint_ids" {
  description = "Map of endpoint name to id."
  value       = module.route53_resolver.endpoint_ids
}

output "endpoint_ip_addresses" {
  description = "Map of endpoint name to its IPv4 addresses, which the DNS servers on the other network have to let in."
  value       = module.route53_resolver.endpoint_ip_addresses
}

output "rule_ids" {
  description = "Map of rule name to id."
  value       = module.route53_resolver.rule_ids
}
