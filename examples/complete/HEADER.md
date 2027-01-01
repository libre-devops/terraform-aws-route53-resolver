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
