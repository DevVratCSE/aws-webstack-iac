data "aws_partition" "current" {}

locals {
  # Graviton instance families have a "g" right after the generation digit (t4g, m7g, c7gn ...).
  architecture = can(regex("^[a-z]+[0-9]+g", split(".", var.instance_type)[0])) ? "arm64" : "amd64"

  # Canonical publishes the current Ubuntu AMI IDs as public SSM parameters, so no
  # publisher account ID needs to be hard-coded here.
  ubuntu_ami_parameter = "/aws/service/canonical/ubuntu/server/${var.ubuntu_release}/stable/current/${local.architecture}/hvm/ebs-gp3/ami-id"

  ami_id = var.ami_id != "" ? var.ami_id : data.aws_ssm_parameter.ubuntu_ami[0].insecure_value

  ssh_ingress_enabled = length(var.admin_cidr_blocks) > 0
}

data "aws_ssm_parameter" "ubuntu_ami" {
  count = var.ami_id == "" ? 1 : 0

  name = local.ubuntu_ami_parameter
}

# ---------------------------------------------------------------------------
# Security group for the app instances
# ---------------------------------------------------------------------------

resource "aws_security_group" "app" {
  name_prefix = "${var.name_prefix}-app-"
  description = "App instances for ${var.name_prefix}"
  vpc_id      = var.vpc_id

  tags = merge(var.tags, { Name = "${var.name_prefix}-app-sg" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "HTTP from the ALB only"
  referenced_security_group_id = var.alb_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
}

resource "aws_vpc_security_group_ingress_rule" "ssh_admin" {
  for_each = toset(var.admin_cidr_blocks)

  security_group_id = aws_security_group.app.id
  description       = "SSH (custom port) from admin range ${each.value}"
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = var.ssh_port
  to_port           = var.ssh_port
}

# Outbound is needed for apt, the SSM agent and the database. Restricting it to
# specific endpoints would require VPC endpoints or an egress proxy (see docs/security.md).
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.app.id
  description       = "Outbound for package updates, SSM and the database"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ---------------------------------------------------------------------------
# IAM: least-privilege instance profile
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "assume_ec2" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "instance" {
  name_prefix        = "${var.name_prefix}-ec2-"
  description        = "Instance role for ${var.name_prefix} app servers"
  assume_role_policy = data.aws_iam_policy_document.assume_ec2.json

  tags = var.tags
}

# AWS-managed baseline for Session Manager / Run Command. Lets operators get a shell
# without opening SSH to the internet.
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.instance.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Write-only access to this stack's backup prefix, plus a scratch prefix the
# Ansible SSM connection plugin uses for file transfer. No list/delete on backups,
# so a compromised instance cannot read or wipe older backups.
data "aws_iam_policy_document" "backups" {
  count = var.enable_backup_bucket_access ? 1 : 0

  statement {
    sid       = "WriteBackups"
    actions   = ["s3:PutObject"]
    resources = ["${var.backup_bucket_arn}/backups/*"]
  }

  statement {
    sid = "AnsibleSsmTransfer"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = ["${var.backup_bucket_arn}/ansible-ssm/*"]
  }
}

resource "aws_iam_role_policy" "backups" {
  count = var.enable_backup_bucket_access ? 1 : 0

  name   = "backup-bucket-write"
  role   = aws_iam_role.instance.id
  policy = data.aws_iam_policy_document.backups[0].json
}

resource "aws_iam_instance_profile" "instance" {
  name_prefix = "${var.name_prefix}-ec2-"
  role        = aws_iam_role.instance.name

  tags = var.tags
}

# ---------------------------------------------------------------------------
# Launch template + Auto Scaling group
# ---------------------------------------------------------------------------

resource "aws_launch_template" "app" {
  name_prefix   = "${var.name_prefix}-app-"
  description   = "Ubuntu ${var.ubuntu_release} app server for ${var.name_prefix}"
  image_id      = local.ami_id
  instance_type = var.instance_type
  key_name      = var.key_name

  update_default_version = true

  user_data = base64encode(templatefile("${path.module}/templates/user_data.sh.tftpl", {
    ssh_port          = var.ssh_port
    app_port          = var.app_port
    health_check_path = var.health_check_path
    name_prefix       = var.name_prefix
  }))

  iam_instance_profile {
    arn = aws_iam_instance_profile.instance.arn
  }

  network_interfaces {
    associate_public_ip_address = var.associate_public_ip_address
    security_groups             = [aws_security_group.app.id]
    delete_on_termination       = true
  }

  # IMDSv2 only, and the token cannot hop out of the instance (e.g. into a container).
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  block_device_mappings {
    device_name = "/dev/sda1"

    ebs {
      volume_size           = var.root_volume_size_gb
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  monitoring {
    # Detailed (1-minute) monitoring is billed; basic 5-minute metrics are enough for dev.
    enabled = var.detailed_monitoring
  }

  tag_specifications {
    resource_type = "instance"
    tags          = merge(var.tags, { Name = "${var.name_prefix}-app", Role = "web" })
  }

  tag_specifications {
    resource_type = "volume"
    tags          = merge(var.tags, { Name = "${var.name_prefix}-app-root" })
  }

  tags = var.tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_autoscaling_group" "app" {
  name_prefix         = "${var.name_prefix}-app-"
  vpc_zone_identifier = var.subnet_ids
  min_size            = var.asg_min_size
  max_size            = var.asg_max_size
  desired_capacity    = var.asg_desired_capacity
  target_group_arns   = [var.target_group_arn]

  health_check_type         = "ELB"
  health_check_grace_period = 300
  default_instance_warmup   = 120

  launch_template {
    id      = aws_launch_template.app.id
    version = aws_launch_template.app.latest_version
  }

  # Replace instances gradually when the launch template changes.
  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = 50
    }
  }

  dynamic "tag" {
    for_each = merge(var.tags, { Name = "${var.name_prefix}-app", Role = "web" })

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    create_before_destroy = true

    precondition {
      condition     = var.asg_min_size <= var.asg_desired_capacity && var.asg_desired_capacity <= var.asg_max_size
      error_message = "Require asg_min_size <= asg_desired_capacity <= asg_max_size."
    }
  }
}

resource "aws_autoscaling_policy" "cpu_target" {
  name                   = "${var.name_prefix}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.app.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value = var.cpu_target_percent
  }
}
