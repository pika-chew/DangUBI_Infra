data "aws_partition" "current" {}

data "aws_iot_endpoint" "data" {
  endpoint_type = "iot:Data-ATS"
}

locals {
  iot_arn_prefix           = "arn:${data.aws_partition.current.partition}:iot:${var.aws_region}:${var.aws_account_id}"
  simulator_rule_name      = "ubi_simulator"
  simulator_topic_prefix   = "ubi-simulator"
  simulator_publish_policy = "${local.simulator_topic_prefix}-publish"
  iot_rule_arn             = "${local.iot_arn_prefix}:rule/${local.simulator_rule_name}"
}

resource "aws_iot_thing" "vehicle" {
  for_each = var.device_csrs

  name       = "${var.name_prefix}-${each.key}"
  attributes = { vehicleId = each.key }
}

resource "aws_iot_certificate" "vehicle" {
  for_each = var.device_csrs

  # CSR에는 공개키만 포함됩니다. 개인키는 로컬에서 보관합니다.
  csr    = each.value
  active = true

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_iot_policy" "simulator" {
  name = local.simulator_publish_policy
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "iot:Connect"
        Resource = [for pattern in ["sim-*-c???", "sim-*-c????", "sim-*-c?????"] : "${local.iot_arn_prefix}:client/${pattern}"]
      },
      {
        Effect = "Allow"
        Action = "iot:Publish"
        Resource = [
          "${local.iot_arn_prefix}:topic/${local.simulator_topic_prefix}/*",
          "${local.iot_arn_prefix}:topic/$aws/rules/${local.simulator_rule_name}/${local.simulator_topic_prefix}/*/*/obd",
        ]
      }
    ]
  })
}

resource "aws_iot_thing_principal_attachment" "vehicle" {
  for_each = var.device_csrs

  thing     = aws_iot_thing.vehicle[each.key].name
  principal = aws_iot_certificate.vehicle[each.key].arn
}

resource "aws_cloudwatch_log_group" "iot_errors" {
  name              = "/aws/iot/${var.name_prefix}-rule-errors"
  retention_in_days = var.log_retention_days
}

resource "aws_iot_topic_rule" "simulator" {
  name        = local.simulator_rule_name
  enabled     = var.rule_enabled
  sql         = "SELECT * FROM '${local.simulator_topic_prefix}/+/+/obd'"
  sql_version = "2016-03-23"

  lambda {
    function_arn = var.lambda_function_arn
  }

  error_action {
    cloudwatch_logs {
      log_group_name = aws_cloudwatch_log_group.iot_errors.name
      role_arn       = aws_iam_role.iot_rule.arn
    }
  }

  depends_on = [time_sleep.iot_iam_propagation]
}
