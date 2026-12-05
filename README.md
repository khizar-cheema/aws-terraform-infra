# AWS Infrastructure with Terraform

A modular, multi-AZ AWS environment built with Terraform (Infrastructure as Code).
It creates a custom VPC with public and private subnets, an EC2 instance in a private
subnet reached through AWS Systems Manager (no SSH), and an Application Load Balancer
in front of it. Terraform state is stored remotely in S3 with state locking.

**Region:** `eu-north-1` | **Environment:** `dev`

## Architecture

```
                         Internet
                             |
                    Internet Gateway
                             |
+----------------------- VPC 10.0.0.0/16 ------------------------+
|                                                                |
|   Public subnets (AZ-a, AZ-b)                                  |
|     - Application Load Balancer  (alb-sg: 80/443 from internet)|
|     - NAT Gateway                                              |
|                         |                                      |
|                         | HTTP 80 (only from alb-sg)           |
|                         v                                      |
|   Private subnets (AZ-a, AZ-b)                                 |
|     - EC2 + nginx  (app-sg, no public IP, access via SSM)      |
|           |                                                    |
|           +--> outbound to internet through the NAT Gateway    |
+----------------------------------------------------------------+
```



## What gets created

| Module | Resources |
|---|---|
| `vpc` | VPC, Internet Gateway, public and private subnets (created with `for_each`), NAT Gateway with Elastic IP, public and private route tables and associations |
| `security-groups` | ALB security group (80/443 from the internet) and app security group (80 only from the ALB security group) |
| `ec2` | Amazon Linux 2023 instance (AMI found with a data source), IAM role and instance profile for SSM, nginx installed through `user_data`, IMDSv2 enforced |
| `alb` | Application Load Balancer, target group with health check, target attachment, HTTP listener |
| `eks` | EKS cluster, IAM roles for the cluster and the nodes, managed node group in the private subnets |


A full `terraform apply` of the `dev` environment creates 32 resources.

## Repository structure

```
aws-terraform-infra/
├── README.md
├── .gitignore
├── environments/
│   └── dev/
│       ├── backend.tf        # S3 remote backend with state locking
│       ├── provider.tf       # AWS provider and default tags
│       ├── main.tf           # calls the modules and connects them
│       └── outputs.tf
└── modules/
    ├── vpc/
    ├── security-groups/
    ├── ec2/
    └── alb/
    └── eks/
```

Modules hold reusable code. The environment only calls them and passes values between
them, for example `module.vpc.vpc_id` into the security-groups module.

## Design decisions

- **Private application tier.** The EC2 instance has no public IP. Only the load balancer is public.
- **Security group chaining.** The app security group allows traffic only from the ALB security group, not from an IP range.
- **No SSH and no key pairs.** Access is through AWS Systems Manager Session Manager, so no inbound port 22 is open and there are no keys to leak.
- **IMDSv2 required** on the instance (`http_tokens = "required"`).
- **Remote state with locking.** State lives in S3 with versioning and `use_lockfile = true`, so two runs cannot write the state at the same time.
- **Default tags.** `Project`, `Environment` and `ManagedBy` are applied to every resource through the provider.
- **`for_each` for subnets.** Adding a subnet is one new line in a map, not a new resource block.

## Prerequisites

- Terraform 1.11 or newer (needed for S3 native state locking)
- AWS CLI configured with credentials that can create the resources above
- An S3 bucket for Terraform state, with versioning enabled, created beforehand

## Usage

1. Open `environments/dev/backend.tf` and set `bucket` to the name of your own state bucket.

2. Deploy:

```bash
cd environments/dev
terraform init
terraform plan
terraform apply
```

3. Test the load balancer (wait 2 to 3 minutes for the health checks to pass):

```bash
curl http://$(terraform output -raw alb_dns_name)
# Hello from dev app server
```

4. Connect to the instance without SSH: EC2 console, select the instance, Connect,
   Session Manager tab.

5. Clean up when you are done:

```bash
terraform destroy
```

## Cost warning

The EKS control plane, the worker nodes, the NAT Gateway and the Application Load Balancer are billed while they exist.
Run `terraform destroy` at the end of every session. The VPC, subnets, route tables
and security groups are free.

## Things I tested

- **Drift detection:** deleted the Internet Gateway in the console, and `terraform plan` detected it and planned to recreate it.
- **Health checks:** stopped nginx on the instance. The target became unhealthy and the ALB returned 503. Starting nginx restored it.
- **State locking:** ran `plan` while another `apply` was waiting for confirmation and got a state lock error. After an interrupted run, I cleared a stale lock with `terraform force-unlock`.

## Design trade-offs and next improvements

Choices made for a cost-conscious dev environment, and how I would extend them for production:

- One NAT Gateway to keep cost down. Production would use one per Availability Zone.
- One EC2 instance. Production would use an Auto Scaling group.
- HTTP listener only. Production would add HTTPS with an ACM certificate.
- Single `dev` environment. Next step is adding `staging` and `prod`.
- - Worker nodes use `t3.small`. Some AWS accounts restrict which instance types can be launched, so the size is a module variable.

## Roadmap

- [x] VPC with public and private subnets
- [x] Security groups module
- [x] EC2 in a private subnet with SSM access
- [x] Application Load Balancer
- [x] Amazon EKS cluster
- [x] Auto Scaling group and HTTPS listener
- [x] CI pipeline for `terraform fmt`, `validate` and `plan`

## Tech used

Terraform, AWS (VPC, EC2, IAM, ALB, EKS, S3, Systems Manager), Kubernetes, Git, GitHub

## Proof it works

Application Load Balancer serving the app from a private subnet:

![ALB test](Docs/alb-test.png)

EKS worker nodes in Ready state, one per private subnet across two Availability Zones:

![EKS nodes](Docs/eks-nodes.png)
