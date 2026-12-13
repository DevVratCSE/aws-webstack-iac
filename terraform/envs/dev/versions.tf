terraform {
  # 1.10+ is required for S3-native state locking (use_lockfile) in backend.tf.
  required_version = ">= 1.10.0, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  # Tags on everything: every taggable resource gets these, on top of module-level tags.
  default_tags {
    tags = local.common_tags
  }
}
