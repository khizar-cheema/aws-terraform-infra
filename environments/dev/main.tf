module "vpc" {
  source   = "../../modules/vpc"
  name     = "dev"
  vpc_cidr = "10.0.0.0/16"

  public_subnets = {
    "eu-north-1a" = "10.0.1.0/24"
    "eu-north-1b" = "10.0.2.0/24"
  }
  private_subnets = {
    "eu-north-1a" = "10.0.11.0/24"
    "eu-north-1b" = "10.0.12.0/24"

  }
}

module "security_groups" {
  source = "../../modules/security-groups"
  name   = "dev"
  vpc_id = module.vpc.vpc_id
}

module "ec2" {
  source    = "../../modules/ec2"
  name      = "dev"
  subnet_id = module.vpc.private_subnet_ids[0]
  sg_id     = module.security_groups.app_sg_id
}

module "alb" {
  source     = "../../modules/alb"
  name       = "dev"
  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.public_subnet_ids
  sg_id      = module.security_groups.alb_sg_id
  target_id  = module.ec2.instance_id
}

module "eks" {
  source        = "../../modules/eks"
  name          = "dev"
  subnet_ids    = module.vpc.private_subnet_ids
  instance_type = "t3.small"
}
