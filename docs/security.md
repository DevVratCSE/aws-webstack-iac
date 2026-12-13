# Security notes

What each control does, and what it defends against. "Accepted risk" items are
deliberate dev trade-offs, also listed in `.checkov.yaml`.

## AWS layer (Terraform)

| Control | Where | Defends against |
|---|---|---|
| App SG admits port 80 **only from the ALB security group** | `compute` | Bypassing the load balancer (and its future WAF/TLS) by hitting instances directly, even when they have public IPs |
| No SSH ingress unless `admin_cidr_blocks` is set; SSH on a custom port | `compute` | Internet-wide SSH brute force; SSM Session Manager gives a shell with IAM auth and CloudTrail logging instead |
| IMDSv2 required, hop limit 1 | `compute` launch template | SSRF bugs stealing instance-role credentials via the metadata service; containers on the host reaching IMDS |
| Encrypted gp3 root volumes, encrypted RDS storage, SSE on S3 | `compute`, `database`, `backups` | Data exposure from leaked snapshots or media |
| Instance role = `AmazonSSMManagedInstanceCore` + `s3:PutObject` on `backups/*` only | `compute` | A compromised instance reading or deleting older backups, or touching anything else in the account |
| RDS in private subnets, `publicly_accessible = false`, SG from app SG only, no egress | `database` | Direct database access from the internet; data exfiltration from the DB host |
| RDS-managed master password in Secrets Manager; IAM DB auth enabled | `database` | Passwords in Terraform state, variables, CI logs |
| S3 public access block + `BucketOwnerEnforced` + TLS-only bucket policy | `backups`, `bootstrap` | Accidental public buckets/ACLs; plaintext transport |
| Versioning + lifecycle on backups and state | `backups`, `bootstrap` | Ransomware-style overwrite/delete; lost state after a bad apply |
| `prevent_destroy` on state bucket and lock table | `bootstrap` | A stray `destroy` wiping every environment's state |
| Default security group stripped of all rules | `network` | Resources silently attached to the permissive default SG |
| ALB `drop_invalid_header_fields`; HTTPS policy `ELBSecurityPolicy-TLS13-1-2-2021-06` | `alb` | HTTP request smuggling via malformed headers; legacy TLS |
| CI uses GitHub OIDC; plan role is read-only and limited to PR events; apply role limited to the protected `dev` environment | `bootstrap/oidc.tf`, workflow | Long-lived AWS keys in GitHub; a PR from a branch applying changes |
| Provider `default_tags` on everything | `envs/dev` | Orphaned, unattributable resources (also used to find leftovers after destroy) |

## Host layer (Ansible `server_hardening`)

| Step | Defends against |
|---|---|
| `PasswordAuthentication no`, `KbdInteractiveAuthentication no`, `AuthenticationMethods publickey` | Password guessing and credential stuffing |
| `PermitRootLogin no` | Direct attacks on the one account that exists on every host; forces attribution to a named user |
| Custom SSH port (`server_hardening_ssh_port`) | Automated scanners that only try port 22. It is noise reduction, not a real barrier |
| `MaxAuthTries 3`, `LoginGraceTime 30`, client-alive timeouts | Slow brute force and abandoned sessions |
| No X11/TCP/agent forwarding, no tunnels | Using the web server as a pivot into the VPC |
| `LogLevel VERBOSE` | Unattributable logins (logs the key fingerprint) |
| Lock-out preflight check | Disabling passwords on a host where no key is installed |
| SSH via `ssh.service` instead of socket activation | Port changes silently not taking effect on Ubuntu 22.10+ |
| UFW default deny inbound; allow SSH (rate-limited with `limit`) and 80 only | Exposed services that were never meant to listen publicly; second layer if a security group is misconfigured |
| fail2ban `sshd` jail (systemd backend, aggressive mode, UFW ban action) | Repeated failed logins from one source |
| unattended-upgrades (security origin) | Known vulnerabilities staying unpatched between maintenance windows |
| sysctl: `rp_filter`, no redirects/source routing, `tcp_syncookies`, `ip_forward=0` | IP spoofing, route manipulation, SYN floods, the host acting as a router |
| sysctl: `kptr_restrict`, `dmesg_restrict`, `ptrace_scope`, `unprivileged_bpf_disabled`, `bpf_jit_harden`, `protected_*links`, `suid_dumpable=0` | Kernel information leaks used to build exploits; process snooping; /tmp link races; secrets in core dumps |
| auditd (optional) rules for identity files, sudoers, sshd and UFW config, root commands | Undetected persistence and privilege changes (detection, not prevention) |

## Web layer (Ansible `web`)

| Header / setting | Defends against |
|---|---|
| `Strict-Transport-Security` (only when the ALB saw HTTPS) | SSL stripping / downgrade on later visits |
| `Content-Security-Policy` (placeholder, tighten per app) | XSS and data injection by restricting script/style/frame sources |
| `X-Content-Type-Options: nosniff` | MIME-sniffing attacks that execute uploaded files as scripts |
| `X-Frame-Options: DENY` + CSP `frame-ancestors 'none'` | Clickjacking |
| `Referrer-Policy: strict-origin-when-cross-origin` | Leaking full URLs (tokens, IDs) to third parties |
| `Permissions-Policy` | Abuse of camera, microphone, geolocation and payment APIs |
| `server_tokens off` | Version fingerprinting |
| Dotfile block (`/.git`, `/.env`) | Source and secret disclosure from deployed files |
| `set_real_ip_from` the VPC CIDR only | Spoofed `X-Forwarded-For` from outside the load balancer |

## Accepted risks (dev)

- Instances have public IPs when the NAT gateway is off (mitigated by SG + UFW).
- No WAF, no ALB access logs, no S3 access logs, no VPC flow logs by default (cost).
- HTTP only until a certificate is configured.
- SNS topic is not KMS-encrypted (CloudWatch cannot publish to a topic using the
  AWS-managed `aws/sns` key; a customer-managed key policy is needed).
- The apply role uses `PowerUserAccess` plus project-scoped IAM. Tighten it before
  sharing the account (roadmap).
- App SG egress is open (apt, SSM). Restricting it needs VPC endpoints or a proxy.
