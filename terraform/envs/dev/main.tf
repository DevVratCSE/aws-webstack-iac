locals {
  name_prefix = "${var.project}-${var.environment}"

  common_tags = merge(
    {
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
      Repository  = "aws-webstack-iac"
      Owner       = var.owner
    },
    var.extra_tags,
  )

  # Without a NAT gateway, private subnets have no route to the internet, so the app
  # instances run in public subnets with a public IP. Their security group still only
  # admits the ALB (and optional admin SSH). See docs/architecture.md "Trade-offs".
  app_subnet_ids     = var.enable_nat_gateway ? module.network.private_subnet_ids : module.network.public_subnet_ids
  app_public_ip      = !var.enable_nat_gateway
  app_health_path    = "/healthz"
  app_port           = 80
  backups_bucket_arn = module.backups.bucket_arn
}

module "network" {
  source = "../../modules/network"

  name_prefix        = local.name_prefix
  vpc_cidr           = var.vpc_cidr
  az_count           = 2
  enable_nat_gateway = var.enable_nat_gateway
  enable_flow_logs   = var.enable_flow_logs
  tags               = local.common_tags
}

module "alb" {
  source = "../../modules/alb"

  name_prefix         = local.name_prefix
  short_name          = var.project
  vpc_id              = module.network.vpc_id
  vpc_cidr            = module.network.vpc_cidr
  public_subnet_ids   = module.network.public_subnet_ids
  ingress_cidr_blocks = var.alb_ingress_cidr_blocks
  target_port         = local.app_port
  health_check_path   = local.app_health_path
  certificate_arn     = var.certificate_arn
  tags                = local.common_tags
}

module "backups" {
  source = "../../modules/backups"

  name_prefix             = local.name_prefix
  force_destroy           = var.backups_force_destroy
  glacier_transition_days = var.backups_glacier_transition_days
  expiration_days         = var.backups_expiration_days
  tags                    = local.common_tags
}

module "compute" {
  source = "../../modules/compute"

  name_prefix                 = local.name_prefix
  vpc_id                      = module.network.vpc_id
  subnet_ids                  = local.app_subnet_ids
  associate_public_ip_address = local.app_public_ip
  alb_security_group_id       = module.alb.security_group_id
  target_group_arn            = module.alb.target_group_arn

  instance_type        = var.instance_type
  ubuntu_release       = var.ubuntu_release
  key_name             = var.key_name
  app_port             = local.app_port
  health_check_path    = local.app_health_path
  ssh_port             = var.ssh_port
  admin_cidr_blocks    = var.admin_cidr_blocks
  asg_min_size         = var.asg_min_size
  asg_max_size         = var.asg_max_size
  asg_desired_capacity = var.asg_desired_capacity

  enable_backup_bucket_access = true
  backup_bucket_arn           = local.backups_bucket_arn

  tags = local.common_tags
}

module "database" {
  source = "../../modules/database"
  count  = var.db_enabled ? 1 : 0

  name_prefix        = local.name_prefix
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids
  allowed_security_groups = {
    app = module.compute.security_group_id
  }

  engine                = var.db_engine
  engine_version        = var.db_engine_version
  instance_class        = var.db_instance_class
  allocated_storage_gb  = var.db_allocated_storage_gb
  backup_retention_days = var.db_backup_retention_days
  multi_az              = false

  # Dev is meant to be destroyed after every session; flip these for anything long-lived.
  deletion_protection      = var.db_deletion_protection
  skip_final_snapshot      = var.db_skip_final_snapshot
  delete_automated_backups = true
  apply_immediately        = true

  tags = local.common_tags
}

module "monitoring" {
  source = "../../modules/monitoring"

  name_prefix             = local.name_prefix
  alarm_email             = var.alarm_email
  asg_name                = module.compute.asg_name
  alb_arn_suffix          = module.alb.alb_arn_suffix
  target_group_arn_suffix = module.alb.target_group_arn_suffix
  enable_rds_alarms       = var.db_enabled
  db_instance_identifier  = var.db_enabled ? module.database[0].db_instance_identifier : ""
  tags                    = local.common_tags
}
