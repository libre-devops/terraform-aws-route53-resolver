# The zones of the region that every account has: Local Zones, which are opted in to, are left out.
data "aws_availability_zones" "available" {
  state = "available"

  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  region = lookup(var.regions, var.loc, "eu-west-2")

  endpoint_name = "rslvr-out-${var.short}-${var.loc}-${terraform.workspace}-min-001"
  vpc_name      = "vpc-${var.short}-${var.loc}-${terraform.workspace}-001"

  # AWS refuses a name that begins sg-, so this one begins secgrp-.
  group_name = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-001"
}

module "vpc" {
  source  = "libre-devops/vpc/aws"
  version = "~> 6.0, >= 6.0.1"

  vpcs = {
    (local.vpc_name) = {
      cidr_block = var.cidr_block

      subnets = {
        "private-a" = { cidr_block = cidrsubnet(var.cidr_block, 8, 0), availability_zone = data.aws_availability_zones.available.names[0] }
        "private-b" = { cidr_block = cidrsubnet(var.cidr_block, 8, 1), availability_zone = data.aws_availability_zones.available.names[1] }
      }
    }
  }
}

module "security_group" {
  source  = "libre-devops/security-group/aws"
  version = "~> 6.0"

  security_groups = {
    (local.group_name) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "DNS from the outbound endpoint"

      egress = {
        for protocol in ["tcp", "udp"] : "dns-${protocol}" => {
          cidr_ipv4   = var.corp_dns_cidr_block
          ip_protocol = protocol
          port        = 53
          description = "DNS to the servers of corp.example.com"
        }
      }
    }
  }
}

# Minimal call: one outbound endpoint in two zones, and one rule that sends the queries of the VPC for
# corp.example.com to two DNS servers on another network. The environment comes from the Terraform
# workspace (terraform.workspace), not a variable.
module "route53_resolver" {
  source = "../../"

  resolver_endpoints = {
    (local.endpoint_name) = {
      direction          = "OUTBOUND"
      security_group_ids = [module.security_group.ids[local.group_name]]

      ip_addresses = {
        for name in ["private-a", "private-b"] : name => { subnet_id = module.vpc.subnet_ids["${local.vpc_name}/${name}"] }
      }
    }
  }

  resolver_rules = {
    "rslvr-rr-${var.short}-${var.loc}-${terraform.workspace}-min-corp" = {
      domain_name       = "corp.example.com"
      resolver_endpoint = local.endpoint_name
      target_ips        = [for number in [4, 5] : { ip = cidrhost(var.corp_dns_cidr_block, number) }]
      vpc_ids           = { main = module.vpc.ids[local.vpc_name] }
    }
  }
}
