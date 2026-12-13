# GitHub Actions to AWS with OIDC (no stored keys)

The `terraform` workflow authenticates with
[`aws-actions/configure-aws-credentials`](https://github.com/aws-actions/configure-aws-credentials)
using a short-lived OIDC token. No AWS access keys are stored in GitHub.

Two roles keep the blast radius small:

| Role | Trusted for (`sub` claim) | Permissions | Stored as |
|---|---|---|---|
| `<project>-github-plan` | `repo:OWNER/REPO:pull_request` | `ReadOnlyAccess` + state bucket objects under `envs/*` + lock table | repo secret `AWS_PLAN_ROLE_ARN` |
| `<project>-github-apply` | `repo:OWNER/REPO:environment:dev` | `PowerUserAccess` + IAM limited to `<project>-*` roles/instance profiles + state | **environment** secret `AWS_APPLY_ROLE_ARN` on `dev` |

Because the apply role trusts only the `dev` environment, a job can assume it only
after the environment's protection rules (required reviewers) approve the run.

## Option A: Terraform (recommended)

```hcl
# terraform/bootstrap/terraform.tfvars
github_repository    = "your-user/aws-webstack-iac"
create_oidc_provider = true   # false if the account already has the GitHub provider
```

```bash
make bootstrap
terraform -chdir=terraform/bootstrap output github_plan_role_arn
terraform -chdir=terraform/bootstrap output github_apply_role_arn
```

## Option B: by hand (console)

1. **Identity provider.** IAM -> Identity providers -> Add provider -> OpenID Connect.
   Provider URL `https://token.actions.githubusercontent.com`, audience
   `sts.amazonaws.com`. (Only one provider per URL can exist in an account.)
2. **Plan role.** IAM -> Roles -> Create role -> Web identity -> the provider above,
   audience `sts.amazonaws.com`. Attach `ReadOnlyAccess`. Then replace the trust
   policy with (placeholders: `123456789012`, `your-user/aws-webstack-iac`):

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [{
       "Effect": "Allow",
       "Principal": { "Federated": "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com" },
       "Action": "sts:AssumeRoleWithWebIdentity",
       "Condition": {
         "StringEquals": {
           "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
           "token.actions.githubusercontent.com:sub": "repo:your-user/aws-webstack-iac:pull_request"
         }
       }
     }]
   }
   ```

   Add an inline policy for state access:

   ```json
   {
     "Version": "2012-10-17",
     "Statement": [
       { "Effect": "Allow", "Action": "s3:ListBucket",
         "Resource": "arn:aws:s3:::webstack-tfstate-123456789012-us-east-1" },
       { "Effect": "Allow", "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
         "Resource": "arn:aws:s3:::webstack-tfstate-123456789012-us-east-1/envs/*" },
       { "Effect": "Allow", "Action": ["dynamodb:DescribeTable", "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem"],
         "Resource": "arn:aws:dynamodb:us-east-1:123456789012:table/webstack-tfstate-lock" }
     ]
   }
   ```

3. **Apply role.** Same as above but with
   `"sub": "repo:your-user/aws-webstack-iac:environment:dev"`, `PowerUserAccess`,
   the same state policy, and the IAM statements from `terraform/bootstrap/oidc.tf`
   (`apply_iam` policy document).

Always use `StringEquals` on `sub`. A wildcard such as `repo:*` or a missing `sub`
condition lets **any** GitHub repository assume the role.

## GitHub configuration

Settings -> Secrets and variables -> Actions:

| Kind | Name | Value |
|---|---|---|
| Secret (repository) | `AWS_PLAN_ROLE_ARN` | plan role ARN |
| Variable | `AWS_REGION` | e.g. `us-east-1` |
| Variable | `TF_STATE_BUCKET` | bootstrap output `state_bucket` |
| Variable | `TF_LOCK_TABLE` | bootstrap output `lock_table` |
| Variable (optional) | `ALARM_EMAIL` | alarm recipient |

Settings -> Environments -> New environment `dev`:

- **Required reviewers**: yourself (and anyone else allowed to apply).
- **Deployment branches**: `main` only.
- Environment secret `AWS_APPLY_ROLE_ARN` = apply role ARN.

Then: Actions -> terraform -> Run workflow -> `action: plan | apply | destroy`.

## Verify

```bash
# The trust policy must pin aud and sub:
aws iam get-role --role-name webstack-github-plan --query 'Role.AssumeRolePolicyDocument'
```

On the first PR, the `plan` job log shows the assumed role in the
`configure-aws-credentials` step, and the plan appears as a PR comment.

## Tightening later

`PowerUserAccess` is broad. Once the stack is stable, replace it with a policy
generated from CloudTrail activity of a full apply/destroy cycle (IAM Access
Analyzer -> *Generate policy*), and add a permissions boundary to the roles the
stack creates.
