variable "query_log_configs" {
  description = <<-EOT
    Query logging configurations to create, keyed by name. Each one records the DNS queries of its VPCs:
    - destination_arn is the ARN of a CloudWatch log group, an S3 bucket or a Firehose stream in the same
      Region. AWS adds the permission to write there by itself, with the credentials that run the apply. The
      README says what a bucket or a stream that Terraform manages needs.
    - vpc_ids is a map of a label of your choice to a VPC id, and each entry is one association.

    tags are added to the module's tags. A change of destination makes a new configuration.
  EOT
  type = map(object({
    destination_arn = string
    vpc_ids         = optional(map(string), {})
    tags            = optional(map(string), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.query_log_configs) : can(regex("^[a-zA-Z0-9_ -]{1,64}$", name)) && !can(regex("^[0-9]+$", name))])
    error_message = "The name of a query logging configuration must be 1 to 64 letters, digits, spaces, hyphens and underscores, and not digits only."
  }

  validation {
    condition     = alltrue([for config in values(var.query_log_configs) : startswith(config.destination_arn, "arn:")])
    error_message = "destination_arn must be the ARN of a CloudWatch log group, an S3 bucket or a Firehose stream, such as arn:aws:logs:eu-west-2:111122223333:log-group:dns-queries."
  }

  validation {
    condition     = alltrue(flatten([for config in values(var.query_log_configs) : [for id in values(config.vpc_ids) : can(regex("^vpc-[0-9a-f]+$", id))]]))
    error_message = "vpc_ids of a query logging configuration must be a map of a label to the id of a VPC, such as vpc-0123456789abcdef0."
  }
}

variable "region" {
  description = "Region to create everything in, which has to be the Region of the VPCs. Unset means the provider's region."
  type        = string
  default     = null
}

variable "resolver_endpoints" {
  description = <<-EOT
    Resolver endpoints to create, keyed by name, which also becomes the Name tag. direction says which way
    the queries go:
    - INBOUND takes queries from your network and answers them as the VPC would.
    - OUTBOUND sends queries from your VPCs to DNS servers on your network, as resolver_rules say.
    - INBOUND_DELEGATION takes queries for a subdomain that your network's DNS servers delegate to a
      private hosted zone.

    security_group_ids has no default. An inbound endpoint needs TCP and UDP 53 in from the networks that
    ask it, and an outbound endpoint TCP and UDP 53 out to its targets. DNS over HTTPS takes TCP 443.

    ip_addresses is a map keyed by a label of your choice, with at least two entries, in two Availability
    Zones. Each has its subnet_id, and an ip or ipv6 if you want an address of your own. Two entries in one
    subnet both need an address of their own.

    protocols is Do53 (plain DNS), DoH (DNS over HTTPS) or DoH-FIPS, or Do53 with one of the other two.
    DoH-FIPS is for INBOUND only, and INBOUND_DELEGATION takes Do53 only. AWS uses Do53 when it is unset.
    resolver_endpoint_type is IPV4, IPV6 or DUALSTACK, and is left to AWS when unset.

    rni_enhanced_metrics_enabled sends metrics for each address of the endpoint to CloudWatch, and
    target_name_server_metrics_enabled, for OUTBOUND only, metrics for each target. Both are off, and both
    have a charge.

    tags are added to the module's tags. timeouts sets the timeouts of an endpoint; each key left unset
    uses the provider's default.
  EOT
  type = map(object({
    direction          = string
    security_group_ids = list(string)

    ip_addresses = map(object({
      subnet_id = string
      ip        = optional(string)
      ipv6      = optional(string)
    }))

    protocols              = optional(list(string))
    resolver_endpoint_type = optional(string)

    rni_enhanced_metrics_enabled       = optional(bool, false)
    target_name_server_metrics_enabled = optional(bool, false)

    tags = optional(map(string), {})

    timeouts = optional(object({
      create = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.resolver_endpoints) : can(regex("^[a-zA-Z0-9_ -]{1,64}$", name)) && !can(regex("^[0-9]+$", name))])
    error_message = "The name of an endpoint must be 1 to 64 letters, digits, spaces, hyphens and underscores, and not digits only."
  }

  validation {
    condition     = alltrue([for endpoint in values(var.resolver_endpoints) : contains(["INBOUND", "INBOUND_DELEGATION", "OUTBOUND"], endpoint.direction)])
    error_message = "direction must be INBOUND, OUTBOUND or INBOUND_DELEGATION."
  }

  validation {
    condition     = alltrue([for endpoint in values(var.resolver_endpoints) : length(endpoint.security_group_ids) > 0])
    error_message = "An endpoint needs at least one security group in security_group_ids: for INBOUND one that lets in TCP and UDP 53 from the networks that ask it, and for OUTBOUND one that lets out TCP and UDP 53 to its targets."
  }

  validation {
    condition     = alltrue(flatten([for endpoint in values(var.resolver_endpoints) : [for id in endpoint.security_group_ids : can(regex("^sg-[0-9a-f]+$", id))]]))
    error_message = "security_group_ids must be ids of security groups, such as sg-0123456789abcdef0."
  }

  validation {
    condition     = alltrue([for endpoint in values(var.resolver_endpoints) : length(endpoint.ip_addresses) >= 2 && length(endpoint.ip_addresses) <= 10])
    error_message = "An endpoint needs at least two ip_addresses, in two Availability Zones, and takes 10 at most. AWS allows 6 until the quota is raised."
  }

  validation {
    condition     = alltrue(flatten([for endpoint in values(var.resolver_endpoints) : [for address in values(endpoint.ip_addresses) : can(regex("^subnet-[0-9a-f]+$", address.subnet_id))]]))
    error_message = "subnet_id must be the id of a subnet, such as subnet-0123456789abcdef0."
  }

  validation {
    condition = alltrue(flatten([
      for endpoint in values(var.resolver_endpoints) : [
        for address in values(endpoint.ip_addresses) : [
          address.ip == null ? true : can(cidrnetmask("${address.ip}/32")),
          address.ipv6 == null ? true : strcontains(address.ipv6, ":") && can(cidrhost("${address.ipv6}/128", 0)),
        ]
      ]
    ]))
    error_message = "ip must be one IPv4 address, such as 10.0.0.10, and ipv6 one IPv6 address, such as 2001:db8::10."
  }

  # The provider tells the addresses of an endpoint apart by subnet and ip, and drops the second of a pair.
  validation {
    condition = alltrue([
      for endpoint in values(var.resolver_endpoints) :
      length(distinct([for address in values(endpoint.ip_addresses) : "${address.subnet_id} ${address.ip == null ? "" : address.ip}"])) == length(endpoint.ip_addresses)
    ])
    error_message = "Two ip_addresses of an endpoint are in the same subnet without an ip of their own. Give each one an ip, or a subnet of its own."
  }

  validation {
    condition = alltrue([
      for endpoint in values(var.resolver_endpoints) : endpoint.protocols == null ? true : (
        length(endpoint.protocols) > 0 && length(setintersection(endpoint.protocols, ["DoH", "DoH-FIPS"])) < 2 && alltrue([
          for protocol in endpoint.protocols : contains(endpoint.direction == "INBOUND" ? ["Do53", "DoH", "DoH-FIPS"] : endpoint.direction == "OUTBOUND" ? ["Do53", "DoH"] : ["Do53"], protocol)
        ])
      )
    ])
    error_message = "protocols must be Do53, or one of DoH and DoH-FIPS, or Do53 with one of those. DoH-FIPS is for an INBOUND endpoint only, and an INBOUND_DELEGATION one takes Do53 only. Leave it out for Do53."
  }

  validation {
    condition     = alltrue([for endpoint in values(var.resolver_endpoints) : endpoint.resolver_endpoint_type == null ? true : contains(["DUALSTACK", "IPV4", "IPV6"], endpoint.resolver_endpoint_type)])
    error_message = "resolver_endpoint_type must be IPV4, IPV6 or DUALSTACK. Leave it out to let AWS choose."
  }

  validation {
    condition     = alltrue([for endpoint in values(var.resolver_endpoints) : endpoint.direction == "OUTBOUND" || !endpoint.target_name_server_metrics_enabled])
    error_message = "Only an OUTBOUND endpoint has targets, so only that one takes target_name_server_metrics_enabled."
  }
}

variable "resolver_rules" {
  description = <<-EOT
    Resolver rules to create, keyed by name, which also becomes the Name tag. A rule says where the queries
    for domain_name, and for every name under it, go:
    - FORWARD, the default for rule_type, sends them to the DNS servers in target_ips, through an outbound
      endpoint: resolver_endpoint, the key of one in resolver_endpoints, or resolver_endpoint_id, the id of
      one made elsewhere.
    - SYSTEM lets the Resolver answer them itself, and takes no endpoint and no targets. It hands a part of
      a forwarded domain back.
    When several rules match a name the most specific one wins, so domain_name can be a whole zone, such as
    corp.example.com, or one host name.

    target_ips takes ip or ipv6 for each DNS server, one kind in a rule. protocol is Do53 unless it is DoH,
    and has to be one that the endpoint has. port is 53, or 443 for DoH, unless given.

    vpc_ids is a map of a label of your choice to a VPC id, and each entry is one association. The rule does
    nothing for a VPC until it has one. Leave it empty for a rule that is shared with AWS RAM and associated
    by the accounts it is shared with.

    tags are added to the module's tags. timeouts sets the timeouts of a rule and its associations; each key
    left unset uses the provider's default.
  EOT
  type = map(object({
    domain_name = string
    rule_type   = optional(string, "FORWARD")

    resolver_endpoint    = optional(string)
    resolver_endpoint_id = optional(string)

    target_ips = optional(list(object({
      ip       = optional(string)
      ipv6     = optional(string)
      port     = optional(number)
      protocol = optional(string, "Do53")
    })), [])

    vpc_ids = optional(map(string), {})
    tags    = optional(map(string), {})

    timeouts = optional(object({
      create = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.resolver_rules) : can(regex("^[a-zA-Z0-9_ -]{1,64}$", name)) && !can(regex("^[0-9]+$", name))])
    error_message = "The name of a rule must be 1 to 64 letters, digits, spaces, hyphens and underscores, and not digits only."
  }

  validation {
    condition     = alltrue([for rule in values(var.resolver_rules) : length(rule.domain_name) >= 1 && length(rule.domain_name) <= 256])
    error_message = "domain_name must be 1 to 256 characters, such as corp.example.com."
  }

  validation {
    condition     = alltrue([for rule in values(var.resolver_rules) : contains(["FORWARD", "SYSTEM"], rule.rule_type)])
    error_message = "rule_type must be FORWARD or SYSTEM."
  }

  validation {
    condition     = alltrue([for rule in values(var.resolver_rules) : rule.rule_type != "FORWARD" || (rule.resolver_endpoint == null) != (rule.resolver_endpoint_id == null)])
    error_message = "A FORWARD rule needs exactly one of resolver_endpoint, the key of an endpoint in resolver_endpoints, and resolver_endpoint_id, the id of one made elsewhere."
  }

  validation {
    condition     = alltrue([for rule in values(var.resolver_rules) : rule.rule_type != "FORWARD" || length(rule.target_ips) > 0])
    error_message = "A FORWARD rule needs at least one DNS server in target_ips."
  }

  validation {
    condition     = alltrue([for rule in values(var.resolver_rules) : rule.rule_type != "SYSTEM" || (rule.resolver_endpoint == null && rule.resolver_endpoint_id == null && length(rule.target_ips) == 0)])
    error_message = "A SYSTEM rule forwards nothing, so it takes no resolver_endpoint, no resolver_endpoint_id and no target_ips."
  }

  validation {
    condition     = alltrue([for rule in values(var.resolver_rules) : rule.resolver_endpoint == null ? true : try(var.resolver_endpoints[rule.resolver_endpoint].direction == "OUTBOUND", false)])
    error_message = "resolver_endpoint must be the key of an endpoint in resolver_endpoints whose direction is OUTBOUND."
  }

  validation {
    condition     = alltrue([for rule in values(var.resolver_rules) : rule.resolver_endpoint_id == null ? true : can(regex("^rslvr-out-[0-9a-z]+$", rule.resolver_endpoint_id))])
    error_message = "resolver_endpoint_id must be the id of an outbound endpoint, such as rslvr-out-0123456789abcdef0."
  }

  validation {
    condition     = alltrue(flatten([for rule in values(var.resolver_rules) : [for target in rule.target_ips : (target.ip == null) != (target.ipv6 == null)]]))
    error_message = "Each entry of target_ips needs exactly one of ip and ipv6."
  }

  validation {
    condition     = alltrue([for rule in values(var.resolver_rules) : alltrue([for target in rule.target_ips : target.ip == null]) || alltrue([for target in rule.target_ips : target.ipv6 == null])])
    error_message = "The target_ips of a rule must be all IPv4 or all IPv6."
  }

  validation {
    condition = alltrue(flatten([
      for rule in values(var.resolver_rules) : [
        for target in rule.target_ips : [
          target.ip == null ? true : can(cidrnetmask("${target.ip}/32")),
          target.ipv6 == null ? true : strcontains(target.ipv6, ":") && can(cidrhost("${target.ipv6}/128", 0)),
        ]
      ]
    ]))
    error_message = "In target_ips, ip must be one IPv4 address, such as 10.100.0.4, and ipv6 one IPv6 address, such as 2001:db8::4."
  }

  validation {
    condition     = alltrue(flatten([for rule in values(var.resolver_rules) : [for target in rule.target_ips : target.port == null ? true : target.port >= 1 && target.port <= 65535 && floor(target.port) == target.port]]))
    error_message = "port must be a whole number from 1 to 65535."
  }

  validation {
    condition     = alltrue(flatten([for rule in values(var.resolver_rules) : [for target in rule.target_ips : contains(["Do53", "DoH"], target.protocol)]]))
    error_message = "protocol must be Do53 or DoH."
  }

  validation {
    condition     = alltrue(flatten([for rule in values(var.resolver_rules) : [for id in values(rule.vpc_ids) : can(regex("^vpc-[0-9a-f]+$", id))]]))
    error_message = "vpc_ids of a rule must be a map of a label to the id of a VPC, such as vpc-0123456789abcdef0."
  }
}

variable "tags" {
  description = "Tags to apply to the endpoints, the rules and the query logging configurations. Each one also gets a Name tag, which is its own name."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "vpc_configs" {
  description = <<-EOT
    DNS settings of VPCs, keyed by a label of your choice. A VPC is left alone unless it is listed here:
    - dnssec_validation is on. The Resolver then checks the signature of public names it looks up itself.
      Forwarded names and private hosted zones are not checked.
    - autodefined_reverse is ENABLE or DISABLE, for the rules that AWS makes for reverse lookups of private
      addresses. Unset leaves the setting of the VPC alone. DISABLE is for a VPC whose reverse lookups are
      forwarded.
  EOT
  type = map(object({
    vpc_id              = string
    dnssec_validation   = optional(bool, true)
    autodefined_reverse = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for config in values(var.vpc_configs) : can(regex("^vpc-[0-9a-f]+$", config.vpc_id))])
    error_message = "vpc_id must be the id of a VPC, such as vpc-0123456789abcdef0."
  }

  validation {
    condition     = length(distinct([for config in values(var.vpc_configs) : config.vpc_id])) == length(var.vpc_configs)
    error_message = "A VPC is in vpc_configs twice. It has one set of DNS settings, so list it once."
  }

  validation {
    condition     = alltrue([for config in values(var.vpc_configs) : config.autodefined_reverse == null ? true : contains(["DISABLE", "ENABLE"], config.autodefined_reverse)])
    error_message = "autodefined_reverse must be ENABLE or DISABLE. Leave it out to leave the setting of the VPC alone."
  }
}
