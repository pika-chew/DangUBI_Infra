# 데이터 파이프라인 알람 → SNS → 알림 Lambda → Slack data-pipeline 채널
#
# 판단(CloudWatch 알람)과 전달(Lambda → Slack)이 모두 AWS 안에서 끝나, 프라이빗·모니터링 VM 장애와 상관없이 알림이 온다.
# 메시지는 프라이빗 Alertmanager의 data-pipeline 알림과 같은 모양으로 Lambda가 만든다(slack_notifier/index.py).
#
# Slack 웹훅 URL은 Terraform state에 남지 않도록 SSM SecureString으로 직접 만든다(최초 1회):
#   aws ssm put-parameter --type SecureString --name /ubi-dev/monitoring/data-pipeline-slack-webhook --value '<웹훅 URL>'

locals {
  slack_notifier_name                 = "${var.name_prefix}-data-pipeline-slack"
  data_pipeline_webhook_parameter     = "/${var.name_prefix}/monitoring/data-pipeline-slack-webhook"
  data_pipeline_webhook_parameter_arn = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter${local.data_pipeline_webhook_parameter}"
}

data "aws_caller_identity" "current" {}

# data-pipeline 채널로 보낼 알람이 게시하는 토픽. 기존 알람 토픽(Chatbot)과 분리한다.
# CKV_AWS_26(SNS 암호화)는 기존 토픽과 같은 이유로 .checkov.yaml에서 제외돼 있다.
resource "aws_sns_topic" "data_pipeline_alarms" {
  name = "${var.name_prefix}-data-pipeline-alarms"
}

# 알람별 메시지 설정(alarm_meta.json)은 Lambda 환경 변수 한도(4KB)를 넘으므로 코드와 같이 zip에 넣는다.
data "archive_file" "slack_notifier" {
  type        = "zip"
  output_path = "${path.module}/build/slack-notifier.zip"

  source {
    filename = "index.py"
    content  = file("${path.module}/slack_notifier/index.py")
  }

  source {
    filename = "alarm_meta.json"
    content  = jsonencode(local.data_pipeline_alarm_meta)
  }
}

resource "aws_cloudwatch_log_group" "slack_notifier" {
  name              = "/aws/lambda/${local.slack_notifier_name}"
  retention_in_days = var.log_retention_days
}

resource "aws_iam_role" "slack_notifier" {
  name = local.slack_notifier_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# AWS 관리형 키(aws/ssm)로 암호화한 파라미터는 키 정책이 계정 안의 SSM 경유 복호화를 허용하므로 kms 권한이 따로 필요 없다.
resource "aws_iam_role_policy" "slack_notifier" {
  name = local.slack_notifier_name
  role = aws_iam_role.slack_notifier.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "WriteLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.slack_notifier.arn}:*"
      },
      {
        Sid      = "ReadWebhook"
        Effect   = "Allow"
        Action   = "ssm:GetParameter"
        Resource = local.data_pipeline_webhook_parameter_arn
      }
    ]
  })
}

resource "aws_lambda_function" "slack_notifier" {
  function_name    = local.slack_notifier_name
  description      = "Send data-pipeline CloudWatch alarms to Slack"
  role             = aws_iam_role.slack_notifier.arn
  runtime          = "python3.13"
  handler          = "index.handler"
  architectures    = ["arm64"]
  memory_size      = 128
  timeout          = 10
  filename         = data.archive_file.slack_notifier.output_path
  source_code_hash = data.archive_file.slack_notifier.output_base64sha256

  environment {
    variables = {
      WEBHOOK_PARAMETER = local.data_pipeline_webhook_parameter
    }
  }

  depends_on = [aws_cloudwatch_log_group.slack_notifier, aws_iam_role_policy.slack_notifier]
}

resource "aws_lambda_permission" "slack_notifier_sns" {
  statement_id  = "AllowDataPipelineAlarmTopic"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.slack_notifier.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.data_pipeline_alarms.arn
}

resource "aws_sns_topic_subscription" "slack_notifier" {
  topic_arn = aws_sns_topic.data_pipeline_alarms.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.slack_notifier.arn
}

# 알림 Lambda가 실패하거나(웹훅 오류 등) SNS가 Lambda를 호출하지 못하면 data-pipeline 알림이 사라진다.
# 그 경우는 기존 알람 토픽(Chatbot → 기존 Slack 채널)으로 알린다.
resource "aws_cloudwatch_metric_alarm" "data_pipeline_notifier_failed" {
  alarm_name          = "${var.name_prefix}-data-pipeline-notifier-failed"
  alarm_description   = "data-pipeline Slack 알림 전달에 실패했습니다. ${local.slack_notifier_name} Lambda 로그와 SSM 웹훅 파라미터를 확인하세요."
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "failed"
    expression  = "FILL(errors, 0) + FILL(undelivered, 0)"
    label       = "알림 전달 실패"
    return_data = true
  }

  metric_query {
    id = "errors"
    metric {
      namespace   = "AWS/Lambda"
      metric_name = "Errors"
      dimensions  = { FunctionName = aws_lambda_function.slack_notifier.function_name }
      stat        = "Sum"
      period      = 60
    }
  }

  metric_query {
    id = "undelivered"
    metric {
      namespace   = "AWS/SNS"
      metric_name = "NumberOfNotificationsFailed"
      dimensions  = { TopicName = aws_sns_topic.data_pipeline_alarms.name }
      stat        = "Sum"
      period      = 60
    }
  }

  alarm_actions = concat([aws_sns_topic.alarms.arn], var.alarm_action_arns)
  ok_actions    = concat([aws_sns_topic.alarms.arn], var.alarm_action_arns)
}
