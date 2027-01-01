<!--
  Header for the minimal example README. Edit this file, then run `just docs`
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

# Minimal example

**Billed while it exists:** each address of an endpoint is charged
[by the hour, and so are the queries through it](https://aws.amazon.com/route53/pricing/). There is one endpoint with two addresses here.
Nothing else in it is.

The smallest useful call to this module: one outbound endpoint in two zones, and one rule that sends the
queries of the VPC for `corp.example.com` to two DNS servers on another network. The VPC and the security
group are there to put it in and to let DNS out of it. The environment comes from the Terraform workspace
(`terraform.workspace`), not a variable. Run it with `just e2e minimal`, which applies the stack then always
destroys it.

There is no way to the other network here, so `corp.example.com` gets no answer. In a stack of your own that
way is a VPN connection, a transit gateway or VPC peering.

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
| <a name="module_route53_resolver"></a> [route53\_resolver](#module\_route53\_resolver) | ../../ | n/a |
| <a name="module_security_group"></a> [security\_group](#module\_security\_group) | libre-devops/security-group/aws | ~> 6.0 |
| <a name="module_vpc"></a> [vpc](#module\_vpc) | libre-devops/vpc/aws | ~> 6.0, >= 6.0.1 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_availability_zones.available](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/availability_zones) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_cidr_block"></a> [cidr\_block](#input\_cidr\_block) | IPv4 range of the VPC. | `string` | `"10.0.0.0/16"` | no |
| <a name="input_corp_dns_cidr_block"></a> [corp\_dns\_cidr\_block](#input\_corp\_dns\_cidr\_block) | IPv4 range of the DNS servers on the other network, outside the range of the VPC. Nothing has to answer there. | `string` | `"10.100.0.0/28"` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short AWS region code used in resource names (for example euw2). | `string` | `"euw2"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to AWS region names. | `map(string)` | <pre>{<br/>  "eun1": "eu-north-1",<br/>  "euw1": "eu-west-1",<br/>  "euw2": "eu-west-2",<br/>  "use1": "us-east-1"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_endpoint_ids"></a> [endpoint\_ids](#output\_endpoint\_ids) | Map of endpoint name to id. |
| <a name="output_endpoint_ip_addresses"></a> [endpoint\_ip\_addresses](#output\_endpoint\_ip\_addresses) | Map of endpoint name to its IPv4 addresses, which the DNS servers on the other network have to let in. |
| <a name="output_rule_ids"></a> [rule\_ids](#output\_rule\_ids) | Map of rule name to id. |
<!-- END_TF_DOCS -->
