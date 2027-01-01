<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

**Billed while it exists:** each address of an endpoint is charged
[by the hour, and so are the queries through it](https://aws.amazon.com/route53/pricing/). There are two endpoints with two addresses each
here. The log group is charged for what it takes in and keeps.

DNS both ways between a VPC, a corporate network and Azure. The environment comes from the Terraform
workspace (`terraform.workspace`), not a variable. Run it with `just e2e complete`, which applies the stack
then always destroys it.

| Part | What it does |
|------|--------------|
| Inbound endpoint | Takes queries from the other two networks, at addresses that are known before the apply. |
| Outbound endpoint | Sends the queries that the rules pick to the other two networks. |
| Rule for `corp.example.com` | Sends the whole zone to the corporate DNS servers. |
| `SYSTEM` rule for `aws.corp.example.com` | Keeps that part of the zone in AWS. |
| Rule for one host name under `monitor.azure.com` | Sends that name alone to Azure, where it is a private endpoint. |
| Query logging | Writes the queries of the VPC to a log group that keeps them for 30 days. |
| `vpc_configs` | Turns DNSSEC validation on for the VPC. |

`azure_target_dns_servers` is what the forwarding rule on the Azure side takes.

There is no way to the other networks here, so the names that are forwarded get no answer. In a stack of your
own that way is a VPN connection, such as the one in
[terraform-aws-vpn-connection](https://github.com/libre-devops/terraform-aws-vpn-connection). The two
endpoints count towards the [quota of 4 in a Region](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/DNSLimitations.html).

The plan warns that the VPC has no flow log, which a test VPC can do without, and says that the check on two
subnets is known after apply, because the subnets are made in the same run.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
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
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.56.0, < 7.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.56.0, < 7.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_logs"></a> [logs](#module\_logs) | libre-devops/cloudwatch-log-group/aws | ~> 6.0 |
| <a name="module_route53_resolver"></a> [route53\_resolver](#module\_route53\_resolver) | ../../ | n/a |
| <a name="module_security_group"></a> [security\_group](#module\_security\_group) | libre-devops/security-group/aws | ~> 6.0 |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/aws | ~> 6.0 |
| <a name="module_vpc"></a> [vpc](#module\_vpc) | libre-devops/vpc/aws | ~> 6.0, >= 6.0.1 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_availability_zones.available](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/availability_zones) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_azure_dns_cidr_block"></a> [azure\_dns\_cidr\_block](#input\_azure\_dns\_cidr\_block) | IPv4 range of the inbound endpoints of an Azure DNS Private Resolver, outside the range of the VPC. Nothing has to answer there. | `string` | `"10.200.0.0/28"` | no |
| <a name="input_cidr_block"></a> [cidr\_block](#input\_cidr\_block) | IPv4 range of the VPC. | `string` | `"10.0.0.0/16"` | no |
| <a name="input_corp_dns_cidr_block"></a> [corp\_dns\_cidr\_block](#input\_corp\_dns\_cidr\_block) | IPv4 range of the DNS servers on the other network, outside the range of the VPC. Nothing has to answer there. | `string` | `"10.100.0.0/28"` | no |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short AWS region code used in resource names (for example euw2). | `string` | `"euw2"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to AWS region names. | `map(string)` | <pre>{<br/>  "eun1": "eu-north-1",<br/>  "euw1": "eu-west-1",<br/>  "euw2": "eu-west-2",<br/>  "use1": "us-east-1"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_azure_target_dns_servers"></a> [azure\_target\_dns\_servers](#output\_azure\_target\_dns\_servers) | Map of inbound endpoint name to what target\_dns\_servers takes in a forwarding rule of an Azure DNS Private Resolver. |
| <a name="output_dnssec_config_ids"></a> [dnssec\_config\_ids](#output\_dnssec\_config\_ids) | Map of vpc\_configs label to the id of its DNSSEC validation. |
| <a name="output_endpoint_ids"></a> [endpoint\_ids](#output\_endpoint\_ids) | Map of endpoint name to id. |
| <a name="output_endpoint_ip_addresses"></a> [endpoint\_ip\_addresses](#output\_endpoint\_ip\_addresses) | Map of endpoint name to its IPv4 addresses. |
| <a name="output_query_log_config_ids"></a> [query\_log\_config\_ids](#output\_query\_log\_config\_ids) | Map of query logging configuration name to id. |
| <a name="output_rule_association_ids"></a> [rule\_association\_ids](#output\_rule\_association\_ids) | Map of `<rule>/<label>` to the id of the rule's association with that VPC. |
| <a name="output_rule_ids"></a> [rule\_ids](#output\_rule\_ids) | Map of rule name to id. |
<!-- END_TF_DOCS -->
