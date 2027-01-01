<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform AWS Route 53 Resolver

Route 53 VPC Resolver keyed by name: DNS both ways between a VPC and a private network, query logs and DNSSEC validation.

[![CI](https://github.com/libre-devops/terraform-aws-route53-resolver/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-aws-route53-resolver/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-aws-route53-resolver?sort=semver&label=release)](https://github.com/libre-devops/terraform-aws-route53-resolver/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-aws-route53-resolver)](./LICENSE)

---

## Overview

A VPC has [a DNS resolver of its own](https://docs.aws.amazon.com/vpc/latest/userguide/AmazonDNS-concepts.html),
which knows public names and private hosted zones. This module joins it to the DNS servers of another network,
such as a data centre or Azure behind a VPN. An endpoint is a set of addresses in your subnets that DNS
queries go through, and a rule says which names go where. The keys of `resolver_endpoints`, `resolver_rules`
and `query_log_configs` are the names, which also become the `Name` tags.

| Setting | Default | Why |
|---------|---------|-----|
| `security_group_ids` | required | An endpoint has to be told who may talk to it. |
| `ip_addresses` | required, two at least | One in each of two Availability Zones, so that DNS answers when one is lost. |
| `protocols` | left to AWS, which uses [`Do53`](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-choose-vpc.html) | Plain DNS, which every DNS server has. `DoH` is DNS over HTTPS. |
| `rni_enhanced_metrics_enabled`, `target_name_server_metrics_enabled` | false | [CloudWatch charges for them](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/monitoring-resolver-with-cloudwatch.html). |
| `rule_type` | `FORWARD` | A rule is there to send names to another network. |
| `port` of a target | 53, or 443 for `DoH` | Where each protocol is served. |
| `dnssec_validation` | true for a VPC in `vpc_configs` | A forged answer for a signed public name is refused. |
| `autodefined_reverse` | unset | The VPC keeps the setting it has. |

Each default can be changed. The module warns at plan about an endpoint with all its addresses in one subnet, a
rule with one target, and DNSSEC validation that is off. When the subnets are made in the same run, the first
plan says that the subnet check is known after apply.

The outputs are maps. By name: `endpoint_ids`, `endpoint_arns`, `endpoint_ip_addresses`, `rule_ids`,
`rule_arns`, `query_log_config_ids` and `query_log_config_arns`. `rule_association_ids` is by `<rule>/<label>`
and `dnssec_config_ids` by label. `azure_target_dns_servers` is for Azure, and `resolver_endpoints` and
`resolver_rules` hold the full resources.

### Endpoints

| `direction` | What it is for |
|-------------|----------------|
| `INBOUND` | [Your network asks the VPC](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-forwarding-inbound-queries.html): its DNS servers forward queries to the addresses of the endpoint. |
| `OUTBOUND` | [The VPC asks your network](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-forwarding-outbound-queries.html): the rules on the endpoint say for which names. |
| `INBOUND_DELEGATION` | Your DNS servers [delegate a subdomain](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-forwarding-inbound-queries.html) to a private hosted zone. The addresses of the endpoint go in the NS and glue records. |

- The security groups of an inbound endpoint [let in TCP and UDP 53](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-forwarding-inbound-queries-values.html)
  from the networks that ask it, and TCP 443 for `DoH`. Those of an outbound endpoint
  [let out TCP and UDP](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-forwarding-outbound-queries-endpoint-values.html) on the port of the targets.
- Rules that narrow have a price: AWS then tracks each connection, and an address can be held to
  [1500 queries a second](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/best-practices-resolver-endpoint-scaling.html).
- An inbound endpoint answers from a private hosted zone only when the zone is
  [associated with the endpoint's VPC](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-choose-vpc.html).

### Rules

- A rule covers its domain and every name under it, and
  [the most specific rule wins](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-overview-forward-vpc-to-network-domain-name-matches.html). So a rule
  for one host name is safe beside one for its zone.
- [A `SYSTEM` rule](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-overview-forward-vpc-to-network-using-rules.html) for a subdomain of a
  forwarded domain hands that part back to the Resolver.
- A rule [wins over a private hosted zone](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/hosted-zone-private-considerations.html) of the same name.
- The targets are [picked at random](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-forwarding-outbound-queries.html), and another is tried when one
  does not answer. So every target has to know the same names.
- Do not associate a rule with the VPC of the inbound endpoint that its queries end up at, directly or through
  another DNS server. [They would go round in a loop](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/best-practices-resolver-endpoints.html).
- `rule_arns` is what [AWS RAM shares](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-rules-managing.html) with another account, which then
  associates the rule with its own VPCs. The queries still go out through the endpoint here.

### Azure as the other side

The usual pair is an [Azure DNS Private Resolver](https://learn.microsoft.com/en-us/azure/dns/dns-private-resolver-overview) at the other end of a
VPN, such as one from [terraform-aws-vpn-connection](https://github.com/libre-devops/terraform-aws-vpn-connection).

**AWS names, asked from Azure.** A rule in an Azure DNS forwarding ruleset sends them to the inbound endpoint.
`azure_target_dns_servers` has its addresses in the shape the rule takes, and an Azure domain name ends with a dot:

```hcl
forwarding_rules = {
  "aws" = {
    ruleset            = "dnsfrs-ldo-uks-prd-001"
    domain_name        = "aws.corp.example.com."
    target_dns_servers = module.route53_resolver.azure_target_dns_servers["rslvr-in-ldo-euw2-prd-001"]
  }
}
```

**Azure names, asked from AWS.** A `FORWARD` rule sends them to the address of the Azure inbound endpoint, which
answers from the private DNS zones
[linked to its virtual network](https://learn.microsoft.com/en-us/azure/dns/private-resolver-endpoints-rulesets).

- For a private endpoint the rule has to be for
  [the public zone name](https://learn.microsoft.com/en-us/azure/private-link/private-endpoint-dns-integration), such as `blob.core.windows.net` or
  `monitor.azure.com`, and never for the `privatelink` one.
- A rule for a whole public zone sends every name in that zone to Azure. A rule for the one host name, such as
  `<name>.uksouth-1.ingest.monitor.azure.com`, is the narrow choice.
- An Azure inbound endpoint has one address, so a rule to a single one has one target, and the plan warns.

### Query logging

The log has [each query that the Resolver does not answer from its cache](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-query-logs.html). The
destination is [in the same Region](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-query-logs-choosing-target-resource.html), and AWS gives itself
the permission to write there:

| Destination | What you need |
|-------------|---------------|
| CloudWatch log group | Nothing more. AWS adds it to [the resource policy of CloudWatch Logs](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/AWS-logs-infrastructure-CWL.html), which has a size limit. A name that begins `/aws/vendedlogs/` lets one statement cover them all. |
| S3 bucket | AWS adds [two statements to the bucket policy](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/AWS-logs-infrastructure-S3.html), `AWSLogDeliveryAclCheck` and `AWSLogDeliveryWrite`. When Terraform manages that policy, put them in it first, or its next apply takes them off. With SSE-KMS the key has to be your own, with a statement for `delivery.logs.amazonaws.com`. |
| Firehose stream | AWS makes [a service-linked role and tags the stream](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/AWS-logs-infrastructure-Firehose.html) `LogDeliveryEnabled = "true"`. When Terraform manages the stream, give it that tag there too. |

Whoever applies this needs `logs:CreateLogDelivery` and the other permissions on those pages.

### DNS settings of a VPC

A VPC is left alone unless it is in `vpc_configs`.

- [DNSSEC validation](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-dnssec-validation.html) covers signed public names that the Resolver looks up
  itself. Forwarded names are for the other DNS server to validate, and private hosted zones are not public names.
- A public name whose signature is broken stops resolving once it is on. Turning it on or off takes some minutes.
- `autodefined_reverse = "DISABLE"` turns off
  [the rules that AWS makes for reverse lookups](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-rules-managing.html#resolver-automatic-forwarding-rules-reverse-dns)
  of private addresses, so that your own rules can forward them. Taking the setting out again leaves the VPC as it
  is, so set `ENABLE` first.

### What a change does

- [A change of security groups](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/resolver-forwarding-inbound-queries-values.html) makes a new endpoint, with new
  addresses unless they are given. Change the rules of the group instead. So does a change of `direction`.
- The new endpoint comes first, so that the rules can move to it before the old one goes. An endpoint with
  addresses of its own needs other ones in the same change, because the old ones are still taken.
- A change of `domain_name` or `rule_type` makes a new rule, and the VPCs are without it until it is associated.

### Quotas and cost

- Each address of an endpoint is [billed by the hour, and the queries through it are billed too](https://aws.amazon.com/route53/pricing/),
  from the moment it exists. An endpoint has two at least.
- Query logs have the [prices of vended logs](https://aws.amazon.com/cloudwatch/pricing/).
- The [default quotas](https://docs.aws.amazon.com/Route53/latest/DeveloperGuide/DNSLimitations.html) are 4 endpoints in a Region and 6 addresses in an endpoint, both of
  which can be raised, and 6 targets in a rule.

### Not in this module

- Rules that delegate a subdomain to your network (`DELEGATE`), and a server name for a `DoH` target. The provider
  has no argument for either.
- Sharing rules with AWS RAM, Resolver DNS Firewall, and Route 53 Profiles.
- Private hosted zones: [terraform-aws-route53-zone](https://github.com/libre-devops/terraform-aws-route53-zone).
- The VPC and the security groups: [terraform-aws-vpc](https://github.com/libre-devops/terraform-aws-vpc) and
  [terraform-aws-security-group](https://github.com/libre-devops/terraform-aws-security-group).

## Azure equivalent

| Azure | AWS | Notes |
|-------|-----|-------|
| Azure DNS Private Resolver inbound endpoint | Resolver inbound endpoint | Azure's has one address, in a subnet of its own. AWS's has two or more. |
| Azure DNS Private Resolver outbound endpoint | Resolver outbound endpoint | |
| DNS forwarding ruleset and its rules | Resolver rules of type `FORWARD` | There is no set on AWS: each rule is associated by itself. |
| Virtual network link on a ruleset | Rule association with a VPC | `vpc_ids`. |
| Azure-provided DNS (168.63.129.16) | Route 53 VPC Resolver | At the VPC's own resolver address, [the base of its range plus two](https://docs.aws.amazon.com/vpc/latest/userguide/AmazonDNS-concepts.html). |
| Private DNS zone | Private hosted zone | Not in this module. [terraform-aws-route53-zone](https://github.com/libre-devops/terraform-aws-route53-zone) makes them. |
| [DNS resolver policy](https://learn.microsoft.com/en-us/azure/dns/dns-security-policy) (domain lists, traffic rules) | Resolver DNS Firewall | Not in this module. |
| DNS resolver policy diagnostic logs | Resolver query logging | `query_log_configs`. |
| None | DNSSEC validation for a VPC | `vpc_configs`. Azure-provided DNS [does not validate](https://learn.microsoft.com/en-us/azure/dns/dnssec). |

Libre DevOps Azure module: [terraform-azurerm-private-dns-resolver](https://github.com/libre-devops/terraform-azurerm-private-dns-resolver).

## Usage

```hcl
module "route53_resolver" {
  source  = "libre-devops/route53-resolver/aws"
  version = "~> 6.0"

  tags = module.tags.tags

  resolver_endpoints = {
    "rslvr-out-ldo-euw2-prd-001" = {
      direction          = "OUTBOUND"
      security_group_ids = [module.security_group.ids[local.group_name]]

      ip_addresses = {
        for name in ["private-a", "private-b"] : name => { subnet_id = module.vpc.subnet_ids["${local.vpc_name}/${name}"] }
      }
    }
  }

  resolver_rules = {
    "corp" = {
      domain_name       = "corp.example.com"
      resolver_endpoint = "rslvr-out-ldo-euw2-prd-001"
      target_ips        = [{ ip = "10.100.0.4" }, { ip = "10.100.0.5" }]
      vpc_ids           = { main = module.vpc.ids[local.vpc_name] }
    }
  }
}
```

The keys of `ip_addresses` and `vpc_ids` are labels of your choice, so that a plan knows how many there are before
the subnets and VPCs exist.

## Examples

- [`examples/minimal`](./examples/minimal) - one outbound endpoint, and one rule to two DNS servers on another network.
- [`examples/complete`](./examples/complete) - both directions, with rules for a corporate zone, a part of it that stays
  in AWS and one host name in Azure, query logging and DNSSEC validation.

Both are billed by the hour for each endpoint address while they exist.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the endpoints and rules this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block they come from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `resolver_endpoint_has_two_addresses` | `aws_route53_resolver_endpoint` | Set `ip_address` at least twice. |
| `resolver_endpoint_has_a_name` | `aws_route53_resolver_endpoint` | Set a `Name` tag. |
| `forward_rule_has_a_target` | `aws_route53_resolver_rule` | Set `target_ip` on a rule of type `FORWARD`. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-aws` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy
recipes mirror the action; `just e2e` applies an example then always destroys it, defaulting to
`minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.27.0, < 7.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.27.0, < 7.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_route53_resolver_config.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_config) | resource |
| [aws_route53_resolver_dnssec_config.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_dnssec_config) | resource |
| [aws_route53_resolver_endpoint.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_endpoint) | resource |
| [aws_route53_resolver_query_log_config.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_query_log_config) | resource |
| [aws_route53_resolver_query_log_config_association.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_query_log_config_association) | resource |
| [aws_route53_resolver_rule.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_rule) | resource |
| [aws_route53_resolver_rule_association.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/route53_resolver_rule_association) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_query_log_configs"></a> [query\_log\_configs](#input\_query\_log\_configs) | Query logging configurations to create, keyed by name. Each one records the DNS queries of its VPCs:<br/>- destination\_arn is the ARN of a CloudWatch log group, an S3 bucket or a Firehose stream in the same<br/>  Region. AWS adds the permission to write there by itself, with the credentials that run the apply. The<br/>  README says what a bucket or a stream that Terraform manages needs.<br/>- vpc\_ids is a map of a label of your choice to a VPC id, and each entry is one association.<br/><br/>tags are added to the module's tags. A change of destination makes a new configuration. | <pre>map(object({<br/>    destination_arn = string<br/>    vpc_ids         = optional(map(string), {})<br/>    tags            = optional(map(string), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_region"></a> [region](#input\_region) | Region to create everything in, which has to be the Region of the VPCs. Unset means the provider's region. | `string` | `null` | no |
| <a name="input_resolver_endpoints"></a> [resolver\_endpoints](#input\_resolver\_endpoints) | Resolver endpoints to create, keyed by name, which also becomes the Name tag. direction says which way<br/>the queries go:<br/>- INBOUND takes queries from your network and answers them as the VPC would.<br/>- OUTBOUND sends queries from your VPCs to DNS servers on your network, as resolver\_rules say.<br/>- INBOUND\_DELEGATION takes queries for a subdomain that your network's DNS servers delegate to a<br/>  private hosted zone.<br/><br/>security\_group\_ids has no default. An inbound endpoint needs TCP and UDP 53 in from the networks that<br/>ask it, and an outbound endpoint TCP and UDP 53 out to its targets. DNS over HTTPS takes TCP 443.<br/><br/>ip\_addresses is a map keyed by a label of your choice, with at least two entries, in two Availability<br/>Zones. Each has its subnet\_id, and an ip or ipv6 if you want an address of your own. Two entries in one<br/>subnet both need an address of their own.<br/><br/>protocols is Do53 (plain DNS), DoH (DNS over HTTPS) or DoH-FIPS, or Do53 with one of the other two.<br/>DoH-FIPS is for INBOUND only, and INBOUND\_DELEGATION takes Do53 only. AWS uses Do53 when it is unset.<br/>resolver\_endpoint\_type is IPV4, IPV6 or DUALSTACK, and is left to AWS when unset.<br/><br/>rni\_enhanced\_metrics\_enabled sends metrics for each address of the endpoint to CloudWatch, and<br/>target\_name\_server\_metrics\_enabled, for OUTBOUND only, metrics for each target. Both are off, and both<br/>have a charge.<br/><br/>tags are added to the module's tags. timeouts sets the timeouts of an endpoint; each key left unset<br/>uses the provider's default. | <pre>map(object({<br/>    direction          = string<br/>    security_group_ids = list(string)<br/><br/>    ip_addresses = map(object({<br/>      subnet_id = string<br/>      ip        = optional(string)<br/>      ipv6      = optional(string)<br/>    }))<br/><br/>    protocols              = optional(list(string))<br/>    resolver_endpoint_type = optional(string)<br/><br/>    rni_enhanced_metrics_enabled       = optional(bool, false)<br/>    target_name_server_metrics_enabled = optional(bool, false)<br/><br/>    tags = optional(map(string), {})<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_resolver_rules"></a> [resolver\_rules](#input\_resolver\_rules) | Resolver rules to create, keyed by name, which also becomes the Name tag. A rule says where the queries<br/>for domain\_name, and for every name under it, go:<br/>- FORWARD, the default for rule\_type, sends them to the DNS servers in target\_ips, through an outbound<br/>  endpoint: resolver\_endpoint, the key of one in resolver\_endpoints, or resolver\_endpoint\_id, the id of<br/>  one made elsewhere.<br/>- SYSTEM lets the Resolver answer them itself, and takes no endpoint and no targets. It hands a part of<br/>  a forwarded domain back.<br/>When several rules match a name the most specific one wins, so domain\_name can be a whole zone, such as<br/>corp.example.com, or one host name.<br/><br/>target\_ips takes ip or ipv6 for each DNS server, one kind in a rule. protocol is Do53 unless it is DoH,<br/>and has to be one that the endpoint has. port is 53, or 443 for DoH, unless given.<br/><br/>vpc\_ids is a map of a label of your choice to a VPC id, and each entry is one association. The rule does<br/>nothing for a VPC until it has one. Leave it empty for a rule that is shared with AWS RAM and associated<br/>by the accounts it is shared with.<br/><br/>tags are added to the module's tags. timeouts sets the timeouts of a rule and its associations; each key<br/>left unset uses the provider's default. | <pre>map(object({<br/>    domain_name = string<br/>    rule_type   = optional(string, "FORWARD")<br/><br/>    resolver_endpoint    = optional(string)<br/>    resolver_endpoint_id = optional(string)<br/><br/>    target_ips = optional(list(object({<br/>      ip       = optional(string)<br/>      ipv6     = optional(string)<br/>      port     = optional(number)<br/>      protocol = optional(string, "Do53")<br/>    })), [])<br/><br/>    vpc_ids = optional(map(string), {})<br/>    tags    = optional(map(string), {})<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to the endpoints, the rules and the query logging configurations. Each one also gets a Name tag, which is its own name. | `map(string)` | `{}` | no |
| <a name="input_vpc_configs"></a> [vpc\_configs](#input\_vpc\_configs) | DNS settings of VPCs, keyed by a label of your choice. A VPC is left alone unless it is listed here:<br/>- dnssec\_validation is on. The Resolver then checks the signature of public names it looks up itself.<br/>  Forwarded names and private hosted zones are not checked.<br/>- autodefined\_reverse is ENABLE or DISABLE, for the rules that AWS makes for reverse lookups of private<br/>  addresses. Unset leaves the setting of the VPC alone. DISABLE is for a VPC whose reverse lookups are<br/>  forwarded. | <pre>map(object({<br/>    vpc_id              = string<br/>    dnssec_validation   = optional(bool, true)<br/>    autodefined_reverse = optional(string)<br/>  }))</pre> | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_azure_target_dns_servers"></a> [azure\_target\_dns\_servers](#output\_azure\_target\_dns\_servers) | Map of INBOUND endpoint name to its IPv4 addresses, each with port 53: what target\_dns\_servers takes in a forwarding rule of an Azure DNS Private Resolver. Known after apply unless each address was given. The endpoint has to have Do53 among its protocols, as it has by default. |
| <a name="output_dnssec_config_ids"></a> [dnssec\_config\_ids](#output\_dnssec\_config\_ids) | Map of vpc\_configs label to the id of its DNSSEC validation, for the VPCs that have it on. |
| <a name="output_endpoint_arns"></a> [endpoint\_arns](#output\_endpoint\_arns) | Map of endpoint name to ARN. |
| <a name="output_endpoint_ids"></a> [endpoint\_ids](#output\_endpoint\_ids) | Map of endpoint name to id: what resolver\_endpoint\_id takes in a rule made elsewhere. |
| <a name="output_endpoint_ip_addresses"></a> [endpoint\_ip\_addresses](#output\_endpoint\_ip\_addresses) | Map of endpoint name to its IPv4 addresses: where the DNS servers of your network send queries for an inbound endpoint, and where queries come from for an outbound one. |
| <a name="output_query_log_config_arns"></a> [query\_log\_config\_arns](#output\_query\_log\_config\_arns) | Map of query logging configuration name to ARN. |
| <a name="output_query_log_config_ids"></a> [query\_log\_config\_ids](#output\_query\_log\_config\_ids) | Map of query logging configuration name to id. |
| <a name="output_resolver_endpoints"></a> [resolver\_endpoints](#output\_resolver\_endpoints) | Map of endpoint name to the full endpoint resource. |
| <a name="output_resolver_rules"></a> [resolver\_rules](#output\_resolver\_rules) | Map of rule name to the full rule resource. |
| <a name="output_rule_arns"></a> [rule\_arns](#output\_rule\_arns) | Map of rule name to ARN: what AWS RAM shares with other accounts. |
| <a name="output_rule_association_ids"></a> [rule\_association\_ids](#output\_rule\_association\_ids) | Map of `<rule>/<label>` to the id of the rule's association with that VPC. |
| <a name="output_rule_ids"></a> [rule\_ids](#output\_rule\_ids) | Map of rule name to id: what another account associates with its VPCs once the rule is shared with it. |
<!-- END_TF_DOCS -->
