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

  inbound_name  = "rslvr-in-${var.short}-${var.loc}-${terraform.workspace}-001"
  outbound_name = "rslvr-out-${var.short}-${var.loc}-${terraform.workspace}-001"
  vpc_name      = "vpc-${var.short}-${var.loc}-${terraform.workspace}-001"

  # AWS refuses a name that begins sg-, so these begin secgrp-.
  inbound_group_name  = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-dns-in"
  outbound_group_name = "secgrp-${var.short}-${var.loc}-${terraform.workspace}-dns-out"

  # Names under /aws/vendedlogs/ keep the resource policy of CloudWatch Logs short.
  log_group_name = "/aws/vendedlogs/route53resolver/${var.short}-${var.loc}-${terraform.workspace}-001"

  subnets = {
    "private-a" = cidrsubnet(var.cidr_block, 8, 0)
    "private-b" = cidrsubnet(var.cidr_block, 8, 1)
  }

  # DNS over TCP and UDP, to and from each of the other networks.
  dns_rules = merge([
    for name, range in { azure = var.azure_dns_cidr_block, corp = var.corp_dns_cidr_block } : {
      for protocol in ["tcp", "udp"] : "${name}-${protocol}" => { cidr_ipv4 = range, ip_protocol = protocol, port = 53, description = "DNS, ${name} network" }
    }
  ]...)
}

module "tags" {
  source  = "libre-devops/tags/aws"
  version = "~> 6.0"

  environment = "prd"
  cost_centre = "1888/67"
  owner       = "platform@example.com"

  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo

  additional_tags = {
    Application = "terraform-aws-route53-resolver"
    ManagedBy   = "Terraform"
  }
}

module "vpc" {
  source  = "libre-devops/vpc/aws"
  version = "~> 6.0, >= 6.0.1"

  region = local.region
  tags   = module.tags.tags

  vpcs = {
    (local.vpc_name) = {
      cidr_block = var.cidr_block

      subnets = {
        for index, name in keys(local.subnets) : name => { cidr_block = local.subnets[name], availability_zone = data.aws_availability_zones.available.names[index] }
      }
    }
  }
}

module "security_group" {
  source  = "libre-devops/security-group/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  security_groups = {
    (local.inbound_group_name) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "DNS to the inbound endpoint"
      ingress     = local.dns_rules
    }
    (local.outbound_group_name) = {
      vpc_id      = module.vpc.ids[local.vpc_name]
      description = "DNS from the outbound endpoint"
      egress      = local.dns_rules
    }
  }
}

module "logs" {
  source  = "libre-devops/cloudwatch-log-group/aws"
  version = "~> 6.0"

  region = local.region
  tags   = module.tags.tags

  log_groups = {
    (local.log_group_name) = { retention_in_days = 30 }
  }
}

# Complete call: DNS both ways between a VPC, a corporate network and Azure, with the queries of the VPC
# logged and public answers validated.
module "route53_resolver" {
  source = "../../"

  region = local.region
  tags   = module.tags.tags

  resolver_endpoints = {
    # Addresses of its own, because the DNS servers on the other networks are told to send queries there.
    (local.inbound_name) = {
      direction          = "INBOUND"
      security_group_ids = [module.security_group.ids[local.inbound_group_name]]

      ip_addresses = {
        for name, range in local.subnets : name => { subnet_id = module.vpc.subnet_ids["${local.vpc_name}/${name}"], ip = cidrhost(range, 10) }
      }
    }

    (local.outbound_name) = {
      direction          = "OUTBOUND"
      security_group_ids = [module.security_group.ids[local.outbound_group_name]]
      tags               = { Purpose = "Forwarding" }

      ip_addresses = {
        for name in keys(local.subnets) : name => { subnet_id = module.vpc.subnet_ids["${local.vpc_name}/${name}"] }
      }
    }
  }

  resolver_rules = {
    # A whole zone, to the corporate DNS servers.
    "rslvr-rr-${var.short}-${var.loc}-${terraform.workspace}-corp" = {
      domain_name       = "corp.example.com"
      resolver_endpoint = local.outbound_name
      target_ips        = [for number in [4, 5] : { ip = cidrhost(var.corp_dns_cidr_block, number) }]
      vpc_ids           = { main = module.vpc.ids[local.vpc_name] }
    }

    # A part of that zone, which the Resolver answers itself.
    "rslvr-rr-${var.short}-${var.loc}-${terraform.workspace}-aws" = {
      domain_name = "aws.corp.example.com"
      rule_type   = "SYSTEM"
      vpc_ids     = { main = module.vpc.ids[local.vpc_name] }
    }

    # One host name, which is a private endpoint in Azure. Every other name under monitor.azure.com
    # resolves as before.
    "rslvr-rr-${var.short}-${var.loc}-${terraform.workspace}-dce" = {
      domain_name       = "dce-example-abcd.uksouth-1.ingest.monitor.azure.com"
      resolver_endpoint = local.outbound_name
      target_ips        = [for number in [4, 5] : { ip = cidrhost(var.azure_dns_cidr_block, number) }]
      vpc_ids           = { main = module.vpc.ids[local.vpc_name] }
    }
  }

  query_log_configs = {
    "rqlc-${var.short}-${var.loc}-${terraform.workspace}-001" = {
      destination_arn = module.logs.arns[local.log_group_name]
      vpc_ids         = { main = module.vpc.ids[local.vpc_name] }
    }
  }

  # DNSSEC validation is on for a VPC that is listed here.
  vpc_configs = {
    main = { vpc_id = module.vpc.ids[local.vpc_name], autodefined_reverse = "ENABLE" }
  }
}
