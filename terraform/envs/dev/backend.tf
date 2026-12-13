# Remote state in S3 with a DynamoDB lock table, both created by terraform/bootstrap.
#
# This is a *partial* configuration on purpose: bucket, table and region are
# account-specific, so they live in backend.hcl (git-ignored). Copy the example:
#
#   cp backend.hcl.example backend.hcl   # then fill in the bootstrap outputs
#   terraform init -backend-config=backend.hcl
#
# CI passes the same values with -backend-config="key=value" flags.
terraform {
  backend "s3" {}
}
