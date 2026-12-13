# Cost

This repo deliberately contains **no price figures**. AWS prices vary by region and
change over time, and free-tier eligibility depends on your account (its age, and
whether it is on the older 12-month free tier or the newer credit-based free plan).
Use the tools below to get numbers for *your* account and region.

## What is billable

Resources that typically cost money while the stack exists, roughly in the order
they tend to matter for a small dev stack:

| Resource | Billed by | Free-tier note | How to avoid it |
|---|---|---|---|
| NAT gateway (`enable_nat_gateway`) | hour + GB processed | not covered | off by default |
| Application Load Balancer | hour + LCU | may be covered on eligible accounts | `make destroy` after each session |
| RDS instance + storage + backup storage | hour + GB-month | `db.t3.micro`/`db.t4g.micro` may be covered on eligible accounts | `db_enabled = false`, or destroy |
| EC2 instances (`t3.micro`/`t4g.micro`) | hour (or second) | may be covered on eligible accounts | `asg_desired_capacity = 1`, destroy |
| Public IPv4 addresses (instances when NAT is off, ALB) | hour per address | check the VPC pricing page | destroy |
| EBS gp3 root volumes | GB-month | may be covered | small `root_volume_size_gb` |
| Secrets Manager secret (RDS master password) | secret-month + API calls | check the Secrets Manager pricing page | destroy |
| CloudWatch alarms, logs (flow logs / DB logs off by default) | alarm-month, GB ingested | some alarms are free | keep optional logs off |
| S3 (state, backups), DynamoDB on-demand lock table | GB-month, requests | usually tiny | lifecycle rules already set |
| AWS Budgets | per budget-day beyond a free allowance | check the Budgets pricing page | one budget is enough |

"May be covered" means: check *Billing and Cost Management -> Free tier* in your
own console. Do not assume.

## Estimate before you apply

### Infracost (optional)

```bash
# one-time: install the CLI from https://www.infracost.io/docs/ and log in
infracost auth login

make cost                     # = infracost breakdown --path terraform/envs/dev
```

Infracost reads the Terraform code and prices resources with list prices. It does
not know your free-tier status, and usage-based items (LCUs, NAT GB, requests) show
as zero unless you add an `infracost-usage.yml`. Treat it as an upper-bound sketch.

### AWS Pricing Calculator

1. Open <https://calculator.aws/> and choose your region.
2. Add: EC2 (instance type x desired capacity, EBS size), Elastic Load Balancing
   (ALB), RDS for PostgreSQL/MySQL (instance class, storage, backup retention),
   VPC (public IPv4 addresses, NAT gateway if you enable it), S3, Secrets Manager.
3. Enter hours for how long you actually keep the stack up (for example
   2 hours/day x 20 days), not 730 hours/month.

### After the fact

*Billing -> Cost Explorer*, grouped by **Tag: Project** (activate `Project` and
`Environment` as cost allocation tags first, under *Billing -> Cost allocation
tags*; activation can take up to a day to show data).

## Set an AWS Budgets alert BEFORE the first apply

Either let Terraform create it (recommended, it lives in the bootstrap stack so it
survives `make destroy`):

```hcl
# terraform/bootstrap/terraform.tfvars
budget_email       = "you@example.com"
monthly_budget_usd = "5"   # a threshold you choose, not an estimate
```

```bash
make bootstrap
```

Or create it by hand:

1. Console -> *Billing and Cost Management -> Budgets -> Create budget*.
2. *Use a template -> Monthly cost budget*, or *Customize* -> *Cost budget*.
3. Period **Monthly**, recurring, fixed amount = the most you are willing to spend.
4. Alerts: **Actual > 50 %** and **Forecasted > 100 %**, email recipient = you.
5. Create, then confirm you received the subscription email if AWS sends one.

CLI equivalent (replace the placeholders; `123456789012` is a placeholder account ID):

```bash
aws budgets create-budget \
  --account-id 123456789012 \
  --budget '{"BudgetName":"webstack-monthly","BudgetLimit":{"Amount":"5","Unit":"USD"},"TimeUnit":"MONTHLY","BudgetType":"COST"}' \
  --notifications-with-subscribers '[{"Notification":{"NotificationType":"ACTUAL","ComparisonOperator":"GREATER_THAN","Threshold":50,"ThresholdType":"PERCENTAGE"},"Subscribers":[{"SubscriptionType":"EMAIL","Address":"you@example.com"}]}]'
```

A budget **alerts**; it does not stop spending. The only reliable guard for a dev
stack is: **`make destroy` at the end of every session** (see
[runbook-destroy.md](runbook-destroy.md)).
