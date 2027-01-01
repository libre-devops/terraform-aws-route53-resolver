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
