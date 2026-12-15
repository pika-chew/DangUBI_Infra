# CloudWatch 알람 → SNS 연결, 콘솔 Slack 채널 설정이 쓸 역할, data-pipeline 알림 Lambda 연결을 모의 provider로 확인합니다.
mock_provider "aws" {
  mock_resource "aws_sns_topic" {
    override_during = plan
    defaults = {
      arn = "arn:aws:sns:ap-northeast-2:123456789012:ubi-dev-alarms"
    }
  }
  mock_resource "aws_cloudwatch_log_group" {
    override_during = plan
    defaults = {
      arn = "arn:aws:logs:ap-northeast-2:123456789012:log-group:/aws/lambda/ubi-dev-data-pipeline-slack"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
}

variables {
  name_prefix                          = "ubi-dev"
  aws_region                           = "ap-northeast-2"
  queue_name                           = "ubi-dev-ingestion"
  dlq_name                             = "ubi-dev-ingestion-dlq"
  queue_age_threshold_seconds          = 300
  processing_function_name             = "ubi-dev-preprocess"
  processing_log_group_name            = "/aws/lambda/ubi-dev-preprocess"
  iot_rule_name                        = "ubi_simulator"
  iot_error_log_group_name             = "/aws/iot/ubi-dev-rule-errors"
  firehose_stream_name                 = "ubi-dev-processed-firehose"
  firehose_log_group_name              = "/aws/kinesisfirehose/ubi-dev"
  firehose_freshness_threshold_seconds = 300
  log_retention_days                   = 14
}

run "pipeline_alarms_publish_to_data_pipeline_topic" {
  command = plan

  module {
    source = "./modules/monitoring"
  }

  override_resource {
    target          = aws_sns_topic.data_pipeline_alarms
    override_during = plan
    values = {
      arn = "arn:aws:sns:ap-northeast-2:123456789012:ubi-dev-data-pipeline-alarms"
    }
  }

  assert {
    condition = alltrue([
      for alarm in aws_cloudwatch_metric_alarm.pipeline :
      alarm.alarm_actions == toset([aws_sns_topic.data_pipeline_alarms.arn]) && alarm.ok_actions == toset([aws_sns_topic.data_pipeline_alarms.arn])
    ])
    error_message = "파이프라인 알람 13개는 알람·복구 시 data-pipeline 토픽으로만 게시해야 합니다."
  }
}

run "loss_alarms_publish_to_data_pipeline_topic" {
  command = plan

  module {
    source = "./modules/monitoring"
  }

  # 두 토픽의 ARN을 다르게 둬야 어느 토픽에 연결됐는지 구분된다.
  override_resource {
    target          = aws_sns_topic.data_pipeline_alarms
    override_during = plan
    values = {
      arn = "arn:aws:sns:ap-northeast-2:123456789012:ubi-dev-data-pipeline-alarms"
    }
  }

  assert {
    condition = alltrue([
      for alarm in [aws_cloudwatch_metric_alarm.iot_input_stopped, aws_cloudwatch_metric_alarm.iot_to_lambda_loss] :
      alarm.alarm_actions == toset([aws_sns_topic.data_pipeline_alarms.arn]) && alarm.ok_actions == toset([aws_sns_topic.data_pipeline_alarms.arn])
    ])
    error_message = "유실·수신 끊김 알람은 data-pipeline 토픽으로만 게시해야 합니다(기존 Chatbot 토픽 제외)."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.iot_input_stopped.treat_missing_data == "breaching" &&
      aws_cloudwatch_metric_alarm.iot_input_stopped.comparison_operator == "LessThanThreshold" &&
      aws_cloudwatch_metric_alarm.iot_input_stopped.threshold == 50
    )
    error_message = "수신 끊김 알람은 데이터 없음도 끊김으로 보고, 10분 50건 미만에서 울려야 합니다."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.iot_to_lambda_loss.threshold == 1
    error_message = "IoT → Lambda 유실 알람 기준은 기본 1%여야 합니다."
  }
}

run "chatbot_role_is_read_only" {
  command = plan

  module {
    source = "./modules/monitoring"
  }

  assert {
    condition = (
      jsondecode(aws_iam_role.chatbot.assume_role_policy).Statement[0].Principal.Service == "chatbot.amazonaws.com" &&
      alltrue([
        for action in jsondecode(aws_iam_role_policy.chatbot.policy).Statement[0].Action :
        startswith(action, "cloudwatch:Get") || startswith(action, "cloudwatch:List")
      ])
    )
    error_message = "Chatbot 역할은 chatbot.amazonaws.com만 맡고 CloudWatch 읽기 권한만 가져야 합니다."
  }
}

run "data_pipeline_notifier_wiring" {
  command = plan

  module {
    source = "./modules/monitoring"
  }

  override_resource {
    target          = aws_sns_topic.data_pipeline_alarms
    override_during = plan
    values = {
      arn = "arn:aws:sns:ap-northeast-2:123456789012:ubi-dev-data-pipeline-alarms"
    }
  }

  assert {
    condition = (
      aws_sns_topic_subscription.slack_notifier.topic_arn == aws_sns_topic.data_pipeline_alarms.arn &&
      aws_sns_topic_subscription.slack_notifier.protocol == "lambda" &&
      aws_lambda_permission.slack_notifier_sns.principal == "sns.amazonaws.com" &&
      aws_lambda_permission.slack_notifier_sns.source_arn == aws_sns_topic.data_pipeline_alarms.arn
    )
    error_message = "data-pipeline 토픽만 알림 Lambda를 호출해야 합니다."
  }

  # 알람별 메시지 설정은 zip 안의 alarm_meta.json으로 들어간다.
  assert {
    condition = alltrue([
      for alarm in concat(values(aws_cloudwatch_metric_alarm.pipeline), [aws_cloudwatch_metric_alarm.iot_input_stopped, aws_cloudwatch_metric_alarm.iot_to_lambda_loss]) :
      alltrue([
        for field in ["service", "title", "severity", "summary", "action", "target"] :
        try(jsondecode(one([for f in data.archive_file.slack_notifier.source : f.content if f.filename == "alarm_meta.json"]))[alarm.alarm_name][field] != "", false)
      ])
    ])
    error_message = "data-pipeline 알람마다 서비스명·제목·심각도·내용·조치·대상이 있어야 합니다."
  }

  assert {
    condition = alltrue([
      for alarm in aws_cloudwatch_metric_alarm.pipeline :
      contains(["critical", "warning"], jsondecode(one([for f in data.archive_file.slack_notifier.source : f.content if f.filename == "alarm_meta.json"]))[alarm.alarm_name].severity)
    ])
    error_message = "심각도는 critical 또는 warning이어야 합니다."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.slack_notifier.policy).Statement[1].Action == "ssm:GetParameter" &&
      endswith(jsondecode(aws_iam_role_policy.slack_notifier.policy).Statement[1].Resource, ":parameter/ubi-dev/monitoring/data-pipeline-slack-webhook")
    )
    error_message = "알림 Lambda는 웹훅 SSM 파라미터 하나만 읽어야 합니다."
  }

  # 알림 Lambda가 실패하면 data-pipeline 토픽이 아니라 기존 토픽(Chatbot)으로 알려야 한다.
  assert {
    condition = (
      aws_cloudwatch_metric_alarm.data_pipeline_notifier_failed.alarm_actions == toset([aws_sns_topic.alarms.arn]) &&
      aws_cloudwatch_metric_alarm.data_pipeline_notifier_failed.ok_actions == toset([aws_sns_topic.alarms.arn])
    )
    error_message = "알림 전달 실패 알람은 기존 알람 토픽으로 게시해야 합니다."
  }
}

run "sync_alarms_publish_to_data_pipeline_topic" {
  command = plan

  module {
    source = "./modules/monitoring"
  }

  variables {
    sync = {
      cloudwatch_namespace   = "DangUBI/Sync"
      user_events_queue_name = "user-events.fifo"
      user_events_dlq_name   = "user-events-dlq.fifo"
    }
  }

  override_resource {
    target          = aws_sns_topic.data_pipeline_alarms
    override_during = plan
    values = {
      arn = "arn:aws:sns:ap-northeast-2:123456789012:ubi-dev-data-pipeline-alarms"
    }
  }

  assert {
    condition = length(aws_cloudwatch_metric_alarm.sync) == 5 && alltrue([
      for alarm in aws_cloudwatch_metric_alarm.sync :
      alarm.alarm_actions == toset([aws_sns_topic.data_pipeline_alarms.arn]) && alarm.ok_actions == toset([aws_sns_topic.data_pipeline_alarms.arn])
    ])
    error_message = "Sync 알람 5개는 data-pipeline 토픽으로만 게시해야 합니다."
  }

  # 파드·노드·DB·네트워크 중 하나라도 멈추면 heartbeat가 오지 않으므로 데이터 없음을 장애로 본다.
  assert {
    condition = (
      aws_cloudwatch_metric_alarm.sync["sync_heartbeat_missing"].namespace == "DangUBI/Sync" &&
      aws_cloudwatch_metric_alarm.sync["sync_heartbeat_missing"].treat_missing_data == "breaching" &&
      aws_cloudwatch_metric_alarm.sync["sync_heartbeat_missing"].comparison_operator == "LessThanThreshold" &&
      aws_cloudwatch_metric_alarm.sync["sync_heartbeat_missing"].evaluation_periods == 5
    )
    error_message = "Sync heartbeat 알람은 5분 동안 데이터가 없으면 울려야 합니다."
  }

  # outbox 지표는 Sync가 보내므로, Sync가 멈춰 데이터가 없을 때 울리던 알람이 해결로 바뀌면 안 된다.
  assert {
    condition = (
      aws_cloudwatch_metric_alarm.sync["sync_outbox_failed"].treat_missing_data == "ignore" &&
      aws_cloudwatch_metric_alarm.sync["sync_outbox_delayed"].treat_missing_data == "ignore"
    )
    error_message = "outbox 알람은 데이터가 없을 때 상태를 유지(ignore)해야 합니다."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.sync["user_events_dlq_not_empty"].dimensions.QueueName == "user-events-dlq.fifo" &&
      aws_cloudwatch_metric_alarm.sync["user_events_queue_old"].dimensions.QueueName == "user-events.fifo"
    )
    error_message = "사용자 이벤트 큐 알람은 user-events 큐와 DLQ를 봐야 합니다."
  }

  assert {
    condition = alltrue([
      for alarm in aws_cloudwatch_metric_alarm.sync :
      contains(keys(jsondecode(one([for f in data.archive_file.slack_notifier.source : f.content if f.filename == "alarm_meta.json"]))), alarm.alarm_name)
    ])
    error_message = "Sync 알람도 Slack 메시지 설정이 있어야 합니다."
  }
}

run "sync_alarms_off_without_queue" {
  command = plan

  module {
    source = "./modules/monitoring"
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.sync) == 0
    error_message = "sync가 null이면 Sync 알람을 만들지 않아야 합니다."
  }
}
