# Scalable Web Application on AWS with ALB and Auto Scaling

A production-style web application running on EC2 behind an Application Load Balancer, spread across two Availability Zones, with a PostgreSQL database on RDS, static assets on CloudFront, WAF protection and full monitoring. All infrastructure is defined in Terraform, so the whole environment can be created or destroyed with a couple of commands.

The application itself is deliberately small: each page shows which EC2 instance and Availability Zone answered the request and records it in the database. That makes load balancing, auto scaling and self-healing visible in a browser.

## Contents

- [Architecture](#architecture)
- [AWS services and why each is used](#aws-services-and-why-each-is-used)
- [Key design decisions](#key-design-decisions)
- [Repository layout](#repository-layout)
- [Cost](#cost)
- [Deployment guide](#deployment-guide)
- [Deploying application updates](#deploying-application-updates)
- [Demo scenarios](#demo-scenarios)
- [Monitoring](#monitoring)
- [Cleanup](#cleanup)
- [Troubleshooting](#troubleshooting)
- [Roadmap](#roadmap)

## Architecture

![Architecture diagram](docs/architecture.svg)

The editable source is [`architecture.drawio`](architecture.drawio) (open it in [diagrams.net](https://app.diagrams.net) or the draw.io VS Code extension). Copies of both the `.drawio` and `.svg` are kept in the repository root and in `docs/`.

### How a request flows

1. The browser resolves the app's hostname (a Route 53 alias record when a custom domain is configured, otherwise the ALB's DNS name).
2. The request enters the VPC through the Internet Gateway and reaches the **Application Load Balancer** in the public subnets. **AWS WAF** inspects it first: clients over the per-IP rate limit get HTTP 429, and SQL injection, XSS and known-bad inputs get HTTP 403.
3. The ALB forwards healthy traffic to an **EC2 instance** in a private subnet. Instances belong to an **Auto Scaling group** across two AZs.
4. The app reads and writes **RDS PostgreSQL** in an isolated database subnet with no route to the internet. The connection uses TLS and the password comes from **Secrets Manager** at start-up.
5. The HTML references CSS and icons on **CloudFront**, which serves them from a private S3 bucket using Origin Access Control.
6. Instances reach the internet only outbound, through a NAT, for OS packages and AWS APIs. Release downloads from S3 use a free **S3 gateway endpoint** instead.

### What the application does

| Endpoint | Purpose |
|---|---|
| `/` | Shows the instance ID and AZ that served the request, stores the visit in PostgreSQL, and draws a strip of the last 40 requests coloured by AZ |
| `/health` | Shallow health check used by the ALB (does not touch the database) |
| `/health/db` | Deep check: returns 200 only if the database is reachable |
| `/api/info` | JSON with instance ID, AZ and the deployed release name |

## AWS services and why each is used

| Service | Role in this project | Why |
|---|---|---|
| VPC | 6 subnets in 2 AZs: public, private app, private DB | Network isolation by tier; only the ALB is internet-facing |
| Internet Gateway, NAT | Inbound to ALB; outbound-only for private instances | Private instances can patch and call AWS APIs without being reachable |
| Security Groups | ALB → app (8080) → DB (5432), chained by SG reference | Least-privilege east-west traffic that does not depend on IPs |
| Network ACL | Stateless filter on the DB subnets | Defence in depth: even a misconfigured SG cannot expose the DB to other subnets |
| ALB + target group | Layer 7 load balancing with `/health` checks | Spreads load across AZs and removes unhealthy instances automatically |
| AWS WAF | Rate limit + AWS managed rule groups (Common, Known Bad Inputs, SQLi) | Covers the main OWASP Top 10 attack classes in front of the app |
| EC2 + Launch Template | Amazon Linux 2023, IMDSv2 only, encrypted gp3 volumes | Hardened, reproducible instance definition |
| Auto Scaling group | Min 2, max 4, target tracking on 50% CPU, ELB health checks, instance refresh | Scales with load, replaces failed instances, rolls out new releases without downtime |
| RDS PostgreSQL 16 | Managed DB, encrypted, automated backups, optional Multi-AZ | No database servers to patch; Multi-AZ gives automatic failover |
| Secrets Manager | RDS-managed master password | The password never appears in code, Terraform variables or state |
| S3 + CloudFront | Static assets in a private bucket served through a CDN | Offloads static traffic from EC2 and caches it at edge locations |
| S3 (artifacts) | Versioned application releases | Instances install whichever release the SSM parameter points to |
| Systems Manager | Session Manager shell access, Parameter Store, Run Command | No SSH keys, no port 22, no bastion host |
| Route 53 + ACM (optional) | Alias record, HTTPS certificate, health check | Custom domain with TLS when you own a domain |
| CloudWatch + SNS | Dashboard, 5 alarms, scaling notifications by email | Problems are visible before users report them |
| IAM | Least-privilege instance role | Instances can only read their own releases, release pointer and DB secret |

## Key design decisions

**Shallow health check.** The ALB checks `/health`, which does not touch the database. If RDS fails over, instances stay in service instead of all being marked unhealthy and replaced at once. A separate `/health/db` endpoint exists for deeper checks.

**Immutable deployments.** Instances are never patched in place. A deploy uploads a new release zip, points an SSM parameter at it, and starts an ASG instance refresh that replaces instances one at a time while keeping at least 50% healthy.

**Secrets fetched at runtime.** `start.sh` reads the database password from Secrets Manager each time the service starts, so it lives only in process memory.

**Cost toggles instead of cut corners.** NAT type and Multi-AZ are variables. `dev.tfvars` uses a single cheap NAT instance and a single-AZ database; `full-ha.tfvars` switches to a NAT Gateway per AZ and Multi-AZ RDS. The architecture and code are identical either way.

**Remote state with locking.** Terraform state lives in a versioned, encrypted S3 bucket with S3-native locking, so two people (or a future pipeline) cannot corrupt it by running at the same time.

## Repository layout

```
.
├── architecture.drawio          editable architecture diagram (diagrams.net)
├── architecture.svg             rendered architecture diagram
├── app/                         Flask application
│   ├── app.py, templates/, static/, tests/
│   └── deploy/                  systemd unit + start script used on EC2
├── terraform/
│   ├── bootstrap/               one-time: S3 bucket for Terraform state
│   └── main/                    the application stack
│       ├── env/                 dev.tfvars (budget) and full-ha.tfvars (production-grade)
│       └── modules/             network, security, database, static_assets,
│                                loadbalancer, compute, dns, monitoring
├── scripts/
│   ├── deploy-release.sh        zero-downtime release of a new app version
│   ├── check-distribution.sh    shows traffic spread across instances/AZs
│   ├── cpu-stress.sh            triggers a scale-out via SSM Run Command
│   └── waf-test.sh              shows WAF blocking SQLi and XSS
└── docs/                        architecture.drawio + architecture.svg
```

## Cost

The default region is **eu-central-1 (Frankfurt)**. Approximate cost with `dev.tfvars` is about **USD 0.10 per hour (~2.50 per day)**. Destroy the stack when you are not using it.

| Component | Notes | How this project handles it |
|---|---|---|
| EC2 t3.micro | Free-tier eligible on eligible accounts | 2 app instances + 1 NAT instance |
| RDS db.t4g.micro, 20 GB | Free-tier eligible in single-AZ only | `db_multi_az = false` in `dev.tfvars` |
| ALB | Hourly + LCU charges | Used as-is |
| CloudFront | Always-free allowance covers this project easily | Used as-is |
| NAT Gateway | **Not free**, hourly + per GB | `dev.tfvars` uses a NAT *instance*; gateways only in `full-ha.tfvars` |
| WAF | **Not free**, monthly fee per ACL and rule, prorated hourly | Toggle with `enable_waf` |
| Public IPv4 addresses | Billed hourly | ALB and NAT only; app instances have none |
| Secrets Manager | Small monthly fee per secret | One secret |
| Route 53 | Hosted zone + domain cost money | Optional; leave `hosted_zone_name` empty |

Create an AWS Budget alert before you start, build and test with `dev.tfvars`, switch to `full-ha.tfvars` only when you need the full HA setup, and run `terraform destroy` when you are done.

## Deployment guide

### Prerequisites

| Tool | Version | Check |
|---|---|---|
| AWS account with admin permissions | | |
| AWS CLI | v2 | `aws --version` |
| Terraform | 1.11 or newer | `terraform version` |
| zip, curl | any | needed by the helper scripts |
| Python | 3.11+ (optional) | only to run the app or tests locally |

### Step 1: Clone the repository

```bash
git clone https://github.com/<your-user>/aws-scalable-webapp.git
cd aws-scalable-webapp
```

### Step 2: Select your AWS credentials

The Terraform provider has no hard-coded profile, so pick the profile in your shell. Every command below must run in a shell where this is set.

```bash
export AWS_PROFILE=<your-profile>      # e.g. a profile from ~/.aws/config or AWS SSO
aws sso login                          # only if the profile uses IAM Identity Center
aws sts get-caller-identity            # must print your account and role
```

### Step 3: Choose your settings

Open `terraform/main/env/dev.tfvars` and review it. The values you are most likely to change:

| Variable | Default | Meaning |
|---|---|---|
| `aws_region` | `eu-central-1` | Region for everything. If you change it, also pass `-var="aws_region=..."` to the bootstrap in step 4 |
| `alarm_email` | empty | Email for alarms and scaling notifications. Uncomment and set it to receive alerts |
| `hosted_zone_name` | empty | An existing Route 53 public zone (e.g. `example.com`) to get `https://app.example.com` with an ACM certificate |
| `enable_waf` | `true` | Set `false` to save the WAF fee |
| `nat_type` | `instance` | `gateway` = managed NAT Gateway per AZ (more expensive) |
| `db_multi_az` | `false` | `true` = standby database in a second AZ |

### Step 4: Create the Terraform state bucket (one time)

```bash
cd terraform/bootstrap
terraform init
terraform apply          # review the plan (4 resources) and type "yes"
cd ../..
```

### Step 5: Connect the main stack to the state bucket

```bash
cd terraform/main
terraform -chdir=../bootstrap output -raw backend_hcl > backend.hcl
cat backend.hcl          # bucket = "webapp-tfstate-..." / region = "eu-central-1"
terraform init -backend-config=backend.hcl
```

`backend.hcl` is git-ignored. You can also create it by copying `backend.hcl.example` and filling in the bucket name.

### Step 6: Review the plan

```bash
terraform plan -var-file=env/dev.tfvars -out=tfplan
```

Expect roughly **73 resources to add** with the default settings. Read through it before continuing.

### Step 7: Deploy

```bash
terraform apply tfplan
```

The first apply takes about **10-15 minutes**, mostly RDS and CloudFront. If you set `alarm_email`, AWS sends a subscription confirmation email: click the link or no alerts will arrive.

### Step 8: Verify

```bash
terraform output app_url
```

Instances need **2-3 minutes** after launch to install packages and pass health checks. Then:

```bash
APP_URL=$(terraform output -raw app_url)
curl "$APP_URL/health"       # {"status":"ok"}
curl "$APP_URL/api/info"     # instance id, AZ and release
cd ../..
./scripts/check-distribution.sh "$APP_URL" 20
```

Open the URL in a browser and refresh a few times: the instance ID and AZ change as the ALB balances requests, and the request counter grows. Other useful outputs: `terraform output dashboard_url`, `asg_name`, `db_endpoint`.

### Running the app locally (optional)

```bash
cd app
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt -r requirements-dev.txt
DISABLE_IMDS=1 python -m pytest -q          # unit tests
DISABLE_IMDS=1 python app.py                # http://localhost:8080 (runs without a database)
```

## Deploying application updates

Terraform uploads the initial release on the first apply. For later code changes in `app/`, use the release script from the repository root:

```bash
export AWS_PROFILE=<your-profile>
./scripts/deploy-release.sh                 # or: ./scripts/deploy-release.sh v2
```

It packages `app/`, uploads the zip to the artifact bucket, points the SSM parameter `/webapp-dev/app/artifact-key` at it, syncs static assets and invalidates CloudFront, then runs a rolling **instance refresh** (one instance at a time, at least 50% healthy) and finally checks that `/api/info` reports the new release. The page footer shows the release name.

Infrastructure changes (anything under `terraform/`) are deployed with `terraform plan` / `terraform apply` as in steps 6-7. If a change touches the launch template, Terraform starts an instance refresh automatically.

### Switching to the full high-availability setup

```bash
cd terraform/main
terraform plan  -var-file=env/full-ha.tfvars -out=tfplan
terraform apply tfplan
```

This replaces the NAT instance with a NAT Gateway per AZ and converts RDS to Multi-AZ. Switch back with `env/dev.tfvars` the same way.

## Demo scenarios

**Load balancing across AZs.** `./scripts/check-distribution.sh $(terraform -chdir=terraform/main output -raw app_url) 30` counts requests per instance and AZ. The page's coloured request strip shows the same thing visually.

**Auto scaling.** `./scripts/cpu-stress.sh $(terraform -chdir=terraform/main output -raw asg_name) 10`, then watch the CloudWatch dashboard. Within a few minutes average CPU crosses 50%, the target tracking alarm fires and the ASG launches extra instances (with an SNS email if configured). When the stress ends, it scales back in.

**Self-healing.** Terminate one app instance in the EC2 console. The ALB stops sending it traffic, the unhealthy-host alarm fires, and the ASG launches a replacement automatically. The site stays up the whole time.

**WAF protection.** `./scripts/waf-test.sh <app-url>`: the normal request returns 200, the SQL injection and XSS attempts return 403. The WAF widget on the dashboard shows the blocked requests.

**Zero-downtime deployment.** Change something visible in `app/templates/index.html`, run `./scripts/deploy-release.sh v2`, and keep refreshing the page while instances are replaced. The footer changes to the new release without errors.

**Bastion-free access.** EC2 → instance → Connect → Session Manager opens a shell without SSH. Try `sudo journalctl -u webapp -n 20` and `sudo cat /var/log/webapp-bootstrap.log`.

**Database failover** (with `full-ha.tfvars`). RDS console → database → Actions → Reboot → "Reboot with failover". The app keeps serving pages; requests briefly show the "database not reachable" notice and recover once the standby is promoted.

## Monitoring

The `webapp-dev-overview` CloudWatch dashboard (`terraform output dashboard_url`) shows requests and errors, response time (average and p95), target health, ASG CPU and instance count, RDS CPU and connections, and WAF allowed vs blocked requests. Alarms cover target 5xx errors, unhealthy hosts, high latency, RDS CPU and low RDS storage; all notify the SNS topic.

## Cleanup

Destroy the application stack:

```bash
export AWS_PROFILE=<your-profile>
cd terraform/main
terraform destroy -var-file=env/dev.tfvars
```

If you are completely done, also remove the state bucket. It is versioned, so empty every object version first:

```bash
cd ../bootstrap
B=$(terraform output -raw state_bucket)
aws s3api delete-objects --bucket "$B" --delete "$(aws s3api list-object-versions --bucket "$B" \
  --query '{Objects: [Versions, DeleteMarkers][][].{Key: Key, VersionId: VersionId}}' --output json)"
terraform destroy
```

Check the Billing console the next day to confirm nothing is still running.

## Troubleshooting

**`terraform init` fails with "bucket does not exist" or access denied.** Step 4 was skipped, `backend.hcl` points at the wrong bucket/region, or `AWS_PROFILE` is not set in this shell.

**CloudFront creation fails with "Your account must be verified".** New AWS accounts sometimes need verification before creating CloudFront distributions. Open a case with AWS Support, then re-run `terraform apply`.

**Targets stay unhealthy.** Connect with Session Manager and read `/var/log/webapp-bootstrap.log`. Usual causes: no outbound internet yet (NAT instance still booting; run `sudo systemctl restart webapp` or terminate the instance and let the ASG replace it), or an error in a new release (`sudo journalctl -u webapp`).

**Page says the database is not reachable.** Check the RDS instance status, then from an instance run `curl localhost:8080/health/db`.

**Instance refresh fails or will not start.** Another refresh may already be running (Terraform starts one when the launch template changes). Wait for it to finish (EC2 → Auto Scaling groups → Instance refresh) and run the script again.

**Error acquiring the state lock.** Another Terraform run is in progress. If you are sure none is, run `terraform force-unlock <lock-id>`.

## Roadmap

- CI/CD with AWS CodePipeline + CodeBuild: `terraform plan`/`apply` with a manual approval stage, and an app pipeline that runs the unit tests and the same steps as `scripts/deploy-release.sh`
- HTTP → HTTPS redirect and HSTS once a domain is configured
- CloudWatch agent for memory metrics and shipping application logs to CloudWatch Logs
- Step scaling on ALB request count alongside CPU target tracking
- Scheduled scaling to zero instances outside working hours to save money
- Separate state and accounts for dev and prod
