terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    # rni_enhanced_metrics_enabled and target_name_server_metrics_enabled arrived in 6.27.0.
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.27.0, < 7.0.0"
    }
  }
}
