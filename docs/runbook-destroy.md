# Runbook: destroy the dev stack

Run this at the end of **every** working session. A stack that is not running costs
nothing; a forgotten one keeps billing (ALB, RDS, public IPs, NAT if enabled).

## 1. Destroy

```bash
make destroy          # asks you to type the environment name, then terraform destroy
```

CI alternative: Actions -> terraform -> Run workflow -> `action: destroy` (needs
approval on the `dev` environment).

Typical duration: several minutes, mostly waiting for RDS and the ALB to delete.

## 2. If destroy fails

| Symptom | Cause | Fix |
|---|---|---|
| `Cannot delete protected DB instance` | `db_deletion_protection = true` | set it to `false`, `make plan apply`, then destroy again |
| `DBSnapshotAlreadyExists` / final snapshot error | `db_skip_final_snapshot = false` and a snapshot with that name exists | delete the old snapshot, or set `db_skip_final_snapshot = true` |
| `BucketNotEmpty` on the backups bucket | `backups_force_destroy = false` | empty all object **versions** (console: *Empty bucket*), or set it to `true` and apply first |
| `DependencyViolation` on a security group or subnet | an ENI is still attached (ALB/RDS/NAT still deleting, or something created outside Terraform) | wait a few minutes and re-run; find the ENI with the command below |
| `Error acquiring the state lock` | a previous run crashed | make sure nothing else is running, then `terraform -chdir=terraform/envs/dev force-unlock <LOCK_ID>` |
| Load balancer deletion protection | `enable_deletion_protection = true` was set | set it back to `false`, apply, destroy |

```bash
# ENIs still using the VPC
aws ec2 describe-network-interfaces \
  --filters Name=vpc-id,Values=<vpc-id> \
  --query 'NetworkInterfaces[].{id:NetworkInterfaceId,desc:Description,status:Status}'
```

## 3. Confirm nothing is left

Everything carries the `Project` and `Environment` tags, so leftovers are easy to
find:

```bash
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=Project,Values=webstack Key=Environment,Values=dev \
  --query 'ResourceTagMappingList[].ResourceARN'
```

An empty list (`[]`) means the stack is gone. The tagging API can lag behind
deletions for a short while; re-check after a few minutes if something shows up.

Also check resources that the tag API may not show, or that outlive the stack:

```bash
aws rds describe-db-snapshots --snapshot-type manual \
  --query 'DBSnapshots[?starts_with(DBSnapshotIdentifier, `webstack-dev`)].DBSnapshotIdentifier'
aws ec2 describe-addresses --query 'Addresses[].{ip:PublicIp,alloc:AllocationId,assoc:AssociationId}'
aws secretsmanager list-secrets --query 'SecretList[?contains(Name, `rds`)].{name:Name,deleted:DeletedDate}'
```

Secrets created by RDS are scheduled for deletion, not removed instantly.

## 4. What intentionally stays

The bootstrap stack (`terraform/bootstrap`) is **not** destroyed: the state bucket,
lock table, budget alert and OIDC roles. They cost little or nothing at rest. To
remove them too (for example when closing the project):

1. Destroy every environment first.
2. Remove `prevent_destroy` from `terraform/bootstrap/main.tf` (both resources).
3. Empty the state bucket, including all versions.
4. `terraform -chdir=terraform/bootstrap destroy`.

## 5. Log it

Note the date and that `get-resources` returned `[]` wherever you track sessions,
so the next session starts from a known-empty account.
