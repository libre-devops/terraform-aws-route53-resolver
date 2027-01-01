# A Resolver endpoint that outlives one Availability Zone, and a forward rule that leads somewhere. In an HCP Terraform or
# Terraform Enterprise policy set they check every aws_route53_resolver_endpoint and aws_route53_resolver_rule in a plan,
# whichever module or resource block it comes from.
policy {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.27.0, < 7.0.0"
    }
  }
}

resource_policy "aws_route53_resolver_endpoint" "resolver_endpoint_has_two_addresses" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.ip_address != null ? core::length(attrs.ip_address) >= 2 : false
    error_message = "Set ip_address at least twice, in subnets of two Availability Zones, so that DNS still answers when one zone is lost."
  }
}

resource_policy "aws_route53_resolver_endpoint" "resolver_endpoint_has_a_name" {
  enforcement_level = "advisory"

  enforce {
    condition     = core::try(attrs.tags["Name"] != null && attrs.tags["Name"] != "", false)
    error_message = "Set a Name tag, so that the endpoint can be found by name where AWS lists resources by tag."
  }
}

resource_policy "aws_route53_resolver_rule" "forward_rule_has_a_target" {
  enforcement_level = "advisory"

  # The other types forward nothing and have no targets.
  filter = attrs.rule_type == "FORWARD"

  enforce {
    condition     = attrs.target_ip != null ? core::length(attrs.target_ip) > 0 : false
    error_message = "Set target_ip to the DNS servers that know the domain, so that the rule has somewhere to send its queries."
  }
}
