# A caller of the module whose references are not known until apply: the VPC, the subnets, the security
# group, the log group and an endpoint for the rules are made in the same run. The aws provider is declared
# here so that the mocked one is passed down.
terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0.0, < 7.0.0"
    }
  }
}

resource "aws_vpc" "this" {
  cidr_block = "10.0.0.0/16"
}

resource "aws_subnet" "a" {
  vpc_id     = aws_vpc.this.id
  cidr_block = "10.0.0.0/24"
}

resource "aws_subnet" "b" {
  vpc_id     = aws_vpc.this.id
  cidr_block = "10.0.1.0/24"
}

resource "aws_security_group" "this" {
  vpc_id      = aws_vpc.this.id
  description = "DNS"
}

resource "aws_cloudwatch_log_group" "this" {
  name = "dns-queries"
}

module "shared_endpoint" {
  source = "../../"

  resolver_endpoints = {
    "rslvr-out-ldo-euw2-tst-shared" = {
      direction          = "OUTBOUND"
      security_group_ids = [aws_security_group.this.id]
      ip_addresses       = { a = { subnet_id = aws_subnet.a.id }, b = { subnet_id = aws_subnet.b.id } }
    }
  }
}

module "route53_resolver" {
  source = "../../"

  resolver_endpoints = {
    "rslvr-in-ldo-euw2-tst-001" = {
      direction          = "INBOUND"
      security_group_ids = [aws_security_group.this.id]
      ip_addresses       = { a = { subnet_id = aws_subnet.a.id }, b = { subnet_id = aws_subnet.b.id } }
    }
  }

  resolver_rules = {
    "corp" = {
      domain_name          = "corp.example.com"
      resolver_endpoint_id = module.shared_endpoint.endpoint_ids["rslvr-out-ldo-euw2-tst-shared"]
      vpc_ids              = { main = aws_vpc.this.id }

      # A DNS server whose address is not known either.
      target_ips = [for name in ["a", "b"] : { ip = module.shared_endpoint.endpoint_ip_addresses["rslvr-out-ldo-euw2-tst-shared"][name == "a" ? 0 : 1] }]
    }
  }

  query_log_configs = {
    "dns-queries" = { destination_arn = aws_cloudwatch_log_group.this.arn, vpc_ids = { main = aws_vpc.this.id } }
  }

  vpc_configs = {
    main = { vpc_id = aws_vpc.this.id, autodefined_reverse = "DISABLE" }
  }
}

output "route53_resolver" {
  description = "Every output of the module."
  value       = module.route53_resolver
}

output "shared_endpoint_id" {
  description = "Id of the endpoint made beside the rules."
  value       = module.shared_endpoint.endpoint_ids["rslvr-out-ldo-euw2-tst-shared"]
}

output "vpc_id" {
  description = "Id of the VPC."
  value       = aws_vpc.this.id
}
