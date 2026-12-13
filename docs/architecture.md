# Architecture

## Overview

```mermaid
flowchart TB
    user([Internet users]) -->|HTTP 80 / HTTPS 443| alb

    subgraph vpc["VPC 10.20.0.0/16 (2 AZs)"]
        subgraph pub["Public subnets (10.20.0.0/24, 10.20.1.0/24)"]
            alb[Application Load Balancer<br/>SG: 80/443 from allow list]
            nat[(NAT gateway<br/>optional, off by default)]
            asg_pub[ASG instances<br/>when NAT is off]
        end
        subgraph priv["Private subnets (10.20.10.0/24, 10.20.11.0/24)"]
            asg_priv[ASG instances<br/>when NAT is on]
            rds[(RDS Postgres/MySQL<br/>encrypted, backups, no public IP)]
        end
    end

    alb -->|HTTP 80, SG to SG| asg_pub
    alb -.->|HTTP 80, SG to SG| asg_priv
    asg_pub -->|5432/3306| rds
    asg_priv -.->|5432/3306| rds
    asg_priv -.->|egress| nat

    asg_pub -->|PutObject backups/| s3[(S3 backups bucket<br/>versioned, encrypted,<br/>Glacier then expire)]
    ssm[SSM Session Manager] -.->|shell without SSH| asg_pub

    cw[CloudWatch alarms<br/>ASG CPU, ALB/target 5xx,<br/>unhealthy hosts, RDS CPU/storage] --> sns[SNS topic] --> mail([Email])

    subgraph state["Bootstrap (separate, kept across destroys)"]
        tfstate[(S3 state bucket)]
        lock[(DynamoDB lock table)]
        budget[AWS Budgets alert]
        oidc[GitHub OIDC roles]
    end
```

## Modules

| Module | Creates | Key inputs |
|---|---|---|
| `network` | VPC, 2 public + 2 private subnets, IGW, route tables, optional single NAT, locked default SG, optional flow logs | `vpc_cidr`, `enable_nat_gateway`, `enable_flow_logs` |
| `alb` | ALB, SG, target group (`/healthz`), HTTP listener, optional HTTPS listener + redirect | `certificate_arn`, `ingress_cidr_blocks` |
| `compute` | Launch template (latest Ubuntu LTS via Canonical's public SSM parameter, IMDSv2, encrypted gp3), ASG with target tracking, instance role (SSM core + write-only backups prefix), app SG | `instance_type`, `asg_*`, `ssh_port`, `admin_cidr_blocks` |
| `database` | RDS instance (Postgres or MySQL), subnet group, SG; password kept in Secrets Manager by RDS | `engine`, `instance_class`, `backup_retention_days` |
| `backups` | S3 bucket: versioning, SSE, public access block, TLS-only policy, lifecycle (Glacier, expiry, noncurrent cleanup) | `glacier_transition_days`, `expiration_days` |
| `monitoring` | SNS topic + email subscription, CloudWatch alarms | `alarm_email`, thresholds |

`terraform/envs/dev` wires the modules together; another environment is a copy of
that folder with its own `backend.hcl` key and `terraform.tfvars`.

## Provisioning flow

1. **`make bootstrap`** (once per account) creates the state bucket, the lock table,
   an optional AWS Budgets alert and optional GitHub OIDC roles. It keeps its own
   state locally on purpose: it is the thing that makes remote state possible.
2. **`make init plan apply`** builds the stack. Instances boot with a tiny
   `user_data` script that moves SSH to the custom port and serves `/healthz`, so
   the ALB marks them healthy before any configuration management runs.
3. **`make ansible-run`** discovers the instances through the `aws_ec2` inventory
   (tags `Project`, `Environment`, `Role=web`) and applies `server_hardening` then
   `web`.
4. **`make destroy`** removes everything except the bootstrap resources.

## Trade-offs

- **No NAT by default.** A NAT gateway is billed by the hour even when idle, which
  dominates the cost of a small dev stack. Without it, private subnets have no route
  out, so instances run in public subnets with a public IPv4 address. The security
  group still admits only the ALB (and SSH only from `admin_cidr_blocks`, empty by
  default), and UFW repeats that policy on the host. Note that AWS bills public IPv4
  addresses too; check the current VPC pricing page. Set `enable_nat_gateway = true`
  to move instances into private subnets.
- **Single NAT gateway.** When enabled, one NAT serves both AZs. That is a single
  point of failure for outbound traffic; production would use one per AZ.
- **TLS ends at the ALB.** ALB to instance traffic is plain HTTP inside the VPC.
  Nginx sends HSTS only when `X-Forwarded-Proto` is `https`.
- **Bootstrap with `user_data`, configure with Ansible.** Baking an AMI (Packer)
  would make scale-out faster and remove the configuration gap after launch; it is
  on the roadmap. For now new ASG instances need an Ansible run (or SSM State
  Manager association) after they launch.
- **RDS manages the master password.** `manage_master_user_password` keeps the
  password out of Terraform state and variables at the cost of a Secrets Manager
  secret.
- **DynamoDB lock table plus S3 lock file.** Terraform 1.10+ supports S3-native
  locking (`use_lockfile`), and HashiCorp has deprecated DynamoDB locking. Both are
  enabled so the repo works with older and newer Terraform; dropping DynamoDB is a
  roadmap item.
