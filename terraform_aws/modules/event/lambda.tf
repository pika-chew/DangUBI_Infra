locals {
  event_functions = {
    post-confirmation    = 4
    vehicle-registration = 10
  }
  event_function_names = {
    for entry in keys(local.event_functions) : entry => "${var.name_prefix}-event-${entry}"
  }
  deployed_event_functions = var.enabled && var.image_uri != null ? local.event_functions : {}
}

resource "aws_cloudwatch_log_group" "event" {
  for_each = local.deployed_event_functions

  name              = "/aws/lambda/${local.event_function_names[each.key]}"
  retention_in_days = var.log_retention_days
}

resource "aws_iam_role" "event" {
  count = length(local.deployed_event_functions) > 0 ? 1 : 0

  name = "${var.name_prefix}-user-events"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "event" {
  count = length(aws_iam_role.event)

  name = "${var.name_prefix}-user-events"
  role = aws_iam_role.event[count.index].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "SendUserEvents"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = one(aws_sqs_queue.user_events[*].arn)
      },
      {
        Sid    = "WriteEventLambdaLogs"
        Effect = "Allow"
        Action = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = [
          for group in values(aws_cloudwatch_log_group.event) : "${group.arn}:log-stream:*"
        ]
      }
    ]
  })
}

resource "aws_iam_role" "vehicle_registration" {
  count = length(aws_iam_role.event)

  name               = local.event_function_names["vehicle-registration"]
  assume_role_policy = aws_iam_role.event[count.index].assume_role_policy
}

resource "aws_iam_role_policy" "vehicle_registration" {
  count = length(aws_iam_role.vehicle_registration)

  name = local.event_function_names["vehicle-registration"]
  role = aws_iam_role.vehicle_registration[count.index].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "SendUserEvents"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = one(aws_sqs_queue.user_events[*].arn)
      },
      {
        Sid      = "WriteVehicleRegistrationLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.event["vehicle-registration"].arn}:log-stream:*"
      },
      {
        Sid      = "UpdateVehicleDetails"
        Effect   = "Allow"
        Action   = "dynamodb:UpdateItem"
        Resource = var.customer_score_table_arn
      }
    ]
  })
}

resource "aws_lambda_function" "event" {
  for_each = local.deployed_event_functions

  function_name = local.event_function_names[each.key]
  role          = each.key == "vehicle-registration" ? one(aws_iam_role.vehicle_registration[*].arn) : one(aws_iam_role.event[*].arn)
  package_type  = "Image"
  image_uri     = var.image_uri
  architectures = ["arm64"]
  memory_size   = 128
  timeout       = each.value

  image_config {
    entry_point = ["/var/task/${each.key}"]
  }

  environment {
    variables = merge(
      { USER_EVENTS_QUEUE_URL = one(aws_sqs_queue.user_events[*].url) },
      each.key == "vehicle-registration" ? { CUSTOMER_SCORE_TABLE_NAME = var.customer_score_table_name } : {}
    )
  }

  lifecycle {
    precondition {
      condition     = startswith(var.image_uri, "${one(aws_ecr_repository.event[*].repository_url)}@sha256:")
      error_message = "The Event image digest must belong to the Event ECR repository."
    }
  }

  depends_on = [aws_ecr_repository_policy.event, aws_iam_role_policy.event, aws_iam_role_policy.vehicle_registration]
}
