locals {
  engine_defaults = {
    postgres = {
      port        = 5432
      log_exports = ["postgresql", "upgrade"]
    }
    mysql = {
      port        = 3306
      log_exports = ["error", "slowquery"]
    }
  }

  port = local.engine_defaults[var.engine].port

  # RDS identifiers: lowercase letters, digits and hyphens, starting with a letter.
  identifier = lower(replace("${var.name_prefix}-${var.engine}", "_", "-"))
}

resource "aws_db_subnet_group" "this" {
  name_prefix = "${local.identifier}-"
  description = "Private subnets for ${local.identifier}"
  subnet_ids  = var.private_subnet_ids

  tags = merge(var.tags, { Name = "${local.identifier}-subnets" })
}

resource "aws_security_group" "db" {
  name_prefix = "${var.name_prefix}-db-"
  description = "Database for ${var.name_prefix}; reachable only from the app security group"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name_prefix}-db-sg" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "from_app" {
  # Map keys are static so for_each works even though the SG IDs are unknown until apply.
  for_each = var.allowed_security_groups

  security_group_id            = aws_security_group.db.id
  description                  = "${var.engine} from ${each.key}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = local.port
  to_port                      = local.port
}

# No egress rules: the database never needs to open outbound connections.

resource "aws_db_instance" "this" {
  identifier_prefix = "${local.identifier}-"

  engine         = var.engine
  engine_version = var.engine_version
  instance_class = var.instance_class
  port           = local.port

  db_name  = var.db_name
  username = var.master_username

  # RDS generates the password and stores it in Secrets Manager, so it never
  # appears in Terraform state or variables.
  manage_master_user_password = true

  allocated_storage     = var.allocated_storage_gb
  max_allocated_storage = var.max_allocated_storage_gb > 0 ? var.max_allocated_storage_gb : null
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = var.kms_key_arn

  db_subnet_group_name   = aws_db_subnet_group.this.name
  vpc_security_group_ids = [aws_security_group.db.id]
  publicly_accessible    = false
  multi_az               = var.multi_az

  iam_database_authentication_enabled = true

  backup_retention_period  = var.backup_retention_days
  backup_window            = var.backup_window
  maintenance_window       = var.maintenance_window
  copy_tags_to_snapshot    = true
  delete_automated_backups = var.delete_automated_backups

  auto_minor_version_upgrade = true
  apply_immediately          = var.apply_immediately

  enabled_cloudwatch_logs_exports = var.enable_log_exports ? local.engine_defaults[var.engine].log_exports : []

  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.identifier}-final"

  tags = merge(var.tags, { Name = local.identifier })
}
