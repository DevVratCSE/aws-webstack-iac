# aws-webstack-iac

Terraform + Ansible that stands up a **hardened, monitored web stack on AWS** with
one command, checks every change with plan-on-PR CI, and keeps the bill in check
with free-tier-friendly defaults, a budget alert, and a destroy-after-every-session
habit.

> Status: every static and container-level check passes (`terraform validate`,
> `tflint` with the AWS ruleset, Checkov, `ansible-lint` production profile, and a
> Molecule run of both roles on Ubuntu 24.04 including the idempotence check).
> It has **not yet been applied to a real AWS account**. See [Verification](#verification).

## The problem

A "simple" web server on AWS quietly needs a lot of things to be right: network
layout across availability zones, a load balancer with health checks, instances
that are patched and locked down, a private encrypted database with backups,
somewhere to put backups, alarms that reach a human, state that a team can share,
CI that shows what will change before it changes, and a way not to get a surprise
bill. This repo does all of that in small, reusable modules you can read in an
afternoon.

## Architecture

```mermaid
flowchart LR
    user([Users]) -->|80/443| alb[ALB]
    subgraph vpc[VPC, 2 AZs]
        alb -->|80, SG to SG| asg[Auto Scaling group<br/>Ubuntu LTS + Nginx<br/>hardened by Ansible]
        asg -->|5432/3306| rds[(RDS Postgres/MySQL<br/>private, encrypted)]
    end
    asg -->|PutObject backups/| s3[(S3 backups<br/>versioned, Glacier, expiry)]
    cw[CloudWatch alarms] --> sns[SNS] --> email([Email])
    gh[GitHub Actions] -->|OIDC, no keys| aws[(S3 state + DynamoDB lock)]
```

Full diagram and module table: [docs/architecture.md](docs/architecture.md).

## Prerequisites

- An AWS account you are allowed to spend a little money in, and credentials for it
  (`aws sso login` or a profile). **Set a budget alert first** (`make bootstrap` can
  do it, see [docs/cost.md](docs/cost.md)).
- Terraform >= 1.10 (CI uses 1.17.3), optionally `tflint`, `checkov`, `infracost`.
- Python 3.11+ for Ansible: `pip install -r ansible/requirements-dev.txt`
  (ansible-core, ansible-lint, molecule, boto3).
- Docker, only for `make ansible-test` (Molecule).
- Optional: the AWS Session Manager plugin, to get a shell without SSH.

## Quick start

```bash
# 0. One-time per account: state bucket, lock table, budget alert (+ CI roles).
cp terraform/bootstrap/terraform.tfvars.example terraform/bootstrap/terraform.tfvars
$EDITOR terraform/bootstrap/terraform.tfvars        # budget_email, monthly_budget_usd
make bootstrap                                       # prints the backend config

# 1. Configure the dev environment.
cd terraform/envs/dev
cp backend.hcl.example backend.hcl                   # paste values from step 0
cp terraform.tfvars.example terraform.tfvars         # alarm_email, sizes, engine
cd -

# 2. Build it.
make init plan                                       # read the plan
make apply
terraform -chdir=terraform/envs/dev output app_url   # "bootstrap: waiting for Ansible"

# 3. Harden and configure the instances. SSH is closed by default: either set
#    admin_cidr_blocks = ["<your-ip>/32"] and key_name in terraform.tfvars (then
#    re-apply), or switch the inventory to the SSM connection (see aws_ec2.yml).
cd ansible && ansible-galaxy collection install -r requirements.yml && cd -
make ansible-run                                     # aws_ec2 inventory -> site.yml

# 4. ALWAYS, at the end of the session:
make destroy
```

Run `make help` for every target.

## What gets created

| Area | Resources |
|---|---|
| Network | VPC, 2 public + 2 private subnets in 2 AZs, internet gateway, route tables, locked-down default SG; optional single NAT gateway and VPC flow logs |
| Load balancing | Internet-facing ALB, target group with `/healthz` checks, HTTP listener; HTTPS listener + HTTP->HTTPS redirect when `certificate_arn` is set |
| Compute | Launch template (latest Ubuntu LTS via Canonical's public SSM parameter, IMDSv2, encrypted gp3), Auto Scaling group (min/max/desired + CPU target tracking), least-privilege instance profile (SSM + write-only backups prefix) |
| Database | RDS PostgreSQL or MySQL (`db_engine`), private subnets, encrypted, automated backups, RDS-managed password in Secrets Manager |
| Backups | S3 bucket with versioning, encryption, public access block, TLS-only policy, lifecycle to Glacier then expiry |
| Monitoring | SNS topic + email subscription; alarms for ASG CPU, ALB 5xx, target 5xx, unhealthy hosts, RDS CPU, RDS free storage |
| Bootstrap | State bucket, DynamoDB lock table, optional AWS Budgets alert, optional GitHub OIDC provider + plan/apply roles |
| Hosts (Ansible) | Key-only SSH on a custom port, no root login, UFW default deny, fail2ban, unattended-upgrades, sysctl hardening, optional auditd; Nginx with security headers and a sample vhost |

Everything is tagged `Project`, `Environment`, `ManagedBy`, `Repository`, `Owner`.

## Security

Defence in depth at three layers: AWS (security groups that reference each other,
IMDSv2, encryption everywhere, private RDS, least-privilege roles, OIDC for CI),
host (SSH keys only, UFW, fail2ban, automatic security updates, kernel hardening)
and HTTP (HSTS when behind HTTPS, CSP, nosniff, frame and referrer policies).
Every control and the attack it addresses is listed in
[docs/security.md](docs/security.md), along with the risks accepted for dev.

## Cost guard

- Defaults aim at free-tier-eligible sizes (`t3.micro`, `db.t3.micro`), no NAT
  gateway, no detailed monitoring, optional logs off. Whether they are actually free
  depends on your account; this repo quotes **no prices**.
- `make cost` runs Infracost if installed; otherwise use the AWS Pricing Calculator
  ([docs/cost.md](docs/cost.md) explains both).
- A monthly AWS Budgets alert lives in the bootstrap stack so it survives destroys.
- **Destroy after every session**: `make destroy`, then confirm with the tag query in
  [docs/runbook-destroy.md](docs/runbook-destroy.md).

## CI

| Workflow | Trigger | Steps |
|---|---|---|
| [`terraform.yml`](.github/workflows/terraform.yml) | PR / push to `main` touching `terraform/` | `fmt -check`, `init -backend=false` + `validate` for every root and module, `tflint`, `checkov` |
| | PR from this repo, once `vars.AWS_REGION` is set | OIDC (plan role) -> `plan` -> plan posted/updated as a PR comment (skipped until AWS is configured) |
| | manual `workflow_dispatch` (`plan`/`apply`/`destroy`) | runs in the protected `dev` environment (required reviewers), OIDC (apply role), applies the saved plan |
| [`ansible.yml`](.github/workflows/ansible.yml) | PR / push touching `ansible/` | `--syntax-check`, `ansible-lint` (production profile), `molecule test` (Docker, Ubuntu 24.04 with systemd) |

Setting up the AWS side: [docs/oidc-setup.md](docs/oidc-setup.md).

## Verification

Run locally on 2026-12-13 (macOS, Docker via Colima):

| Check | Command | Result |
|---|---|---|
| Formatting | `make fmt-check` | clean |
| Validate | `make validate` (Terraform 1.17.3, AWS provider 6.75.0) | bootstrap, `envs/dev` and all 6 modules valid |
| Lint | `make tflint` (TFLint 0.66.0, AWS ruleset 0.50.0) | 0 issues |
| Policy | `checkov --config-file .checkov.yaml -d terraform` | 236 passed, 0 failed |
| Cross-checks | `make offline-check` | 0 problems (module inputs/outputs, `templatefile()` placeholders, tfvars keys, Ansible var names, SSH port in all 7 places) |
| Ansible lint | `cd ansible && ansible-lint --profile production` | 0 failures, 0 warnings |
| Roles on a real OS | `make ansible-test` (Molecule, Ubuntu 24.04 with systemd) | converge 42 tasks; idempotence: 0 changed on the second run; verify play 23 tasks, all passed |

The first Molecule run failed the idempotence check: the `community.general.ufw`
module cannot read the logging level while UFW is inactive (as it is in the test
container) and reported "changed" on every run. The role now compares with
`/etc/ufw/ufw.conf` first, and `verify.yml` asserts the level was written.

Not done yet: a real `make plan` / `apply` against an AWS account.

## Design trade-offs

- **No NAT by default** -> instances sit in public subnets with public IPs, but only
  the ALB's security group can reach them. Flip `enable_nat_gateway` for private
  instances.
- **`user_data` bootstraps, Ansible configures.** Simple and transparent, but new ASG
  instances are only fully configured after an Ansible run. Baking an AMI with
  Packer (roadmap) removes that gap.
- **TLS terminates at the ALB**; target traffic is HTTP inside the VPC.
- **Bootstrap uses local state** because it creates the remote backend.
- **DynamoDB + S3 lock file**: requested DynamoDB locking is kept, and `use_lockfile`
  is enabled as the forward path since HashiCorp deprecated DynamoDB locking.
- **Dev defaults favour destroyability** (no deletion protection, no final snapshot,
  `force_destroy` on the backups bucket). The module defaults are the safe ones; the
  dev environment overrides them on purpose.

## Roadmap

- Packer AMI with the Ansible roles baked in; ASG instance refresh on new AMI.
- SSM State Manager association to run the playbook on every new instance.
- ALB access logs, optional WAF, CloudWatch agent for memory/disk metrics and logs.
- Second environment (`envs/prod`) with NAT per AZ, Multi-AZ RDS, deletion protection.
- Drop DynamoDB locking in favour of `use_lockfile` only.
- Tighten the CI apply role from `PowerUserAccess` to a generated policy.
- Pin GitHub Actions to commit SHAs; Renovate/Dependabot for providers and actions.
- Terratest or `terraform test` for module contracts.

## Repository layout

```
terraform/
  bootstrap/          state bucket, lock table, budget, GitHub OIDC roles (local state)
  envs/dev/           root module: wiring, variables, outputs, backend
  modules/            network, alb, compute, database, backups, monitoring
ansible/
  roles/              server_hardening, web
  inventory/          aws_ec2.yml (dynamic), static/hosts.yml
  molecule/default/   Docker scenario with verify assertions
  site.yml
.github/workflows/    terraform.yml, ansible.yml
docs/                 architecture, security, cost, oidc-setup, runbook-destroy
scripts/              offline_check.py
```

## License

[MIT](LICENSE) (c) 2026 Dev Vrat
