# 데이터 유실·수신 끊김 알람. alarms.tf의 오류 알람은 서비스가 실패를 기록해야 울리므로,
# 데이터가 아예 안 들어오거나 오류 없이 줄어드는 경우를 여기서 따로 본다.
#
# 구간 앞뒤 건수 비교는 IoT → Lambda만 한다. 2026-12-07~14 1시간 단위 차이가
#   IoT TopicMatch vs Lambda Invocations          ±0.09%
#   Lambda Invocations vs Firehose IncomingRecords −2.6 ~ +1.6%
#   Firehose IncomingRecords vs DeliveryToS3.Records −3.3 ~ +5.5%
# 였다. 뒤의 두 구간은 같은 레코드가 지표마다 다른 시각에 기록돼 흔들리므로 비교 알람으로 쓰지 않는다
# (실패는 alarms.tf의 Firehose·Lambda 오류 알람이 잡는다).
#
# 두 알람은 data-pipeline 토픽으로 게시해 알림 Lambda가 Slack data-pipeline 채널로 보낸다(slack_notifier.tf).

# 알림 Lambda가 Slack 메시지를 만들 때 쓰는 값(필드 설명은 alarms.tf 위 주석). alarms.tf의 13개 알람과 sync_alarms.tf의 Sync 알람 것도 여기서 합친다.
locals {
  loss_alarm_slack = {
    iot_input_stopped = {
      service       = "IoT Core"
      title         = "IoT 수신 끊김"
      severity      = "critical"
      summary       = "IoT Core 수신이 10분 동안 ${var.iot_input_min_per_10min}건 미만입니다"
      action        = "시뮬레이터 실행 상태와 IoT 연결 확인"
      target        = var.iot_rule_name
      log_group     = null
      value_label   = "최근 10분"
      unit          = "건"
      value_scale   = 1
      send_resolved = true
    }
    iot_to_lambda_loss = {
      service       = "IoT Core"
      title         = "IoT → Lambda 유실 감지"
      severity      = "warning"
      summary       = "1시간 동안 Lambda 호출이 IoT 수신보다 적습니다"
      action        = "IoT 규칙 오류 로그와 Lambda 이벤트 대기·폐기 알람 확인"
      target        = "${var.iot_rule_name} → ${var.processing_function_name}"
      log_group     = null
      value_label   = "최근 1시간"
      unit          = "%"
      value_scale   = 1
      send_resolved = true
    }
  }

  data_pipeline_alarm_meta = merge(
    {
      (aws_cloudwatch_metric_alarm.iot_input_stopped.alarm_name)  = local.loss_alarm_slack.iot_input_stopped
      (aws_cloudwatch_metric_alarm.iot_to_lambda_loss.alarm_name) = local.loss_alarm_slack.iot_to_lambda_loss
    },
    { for key, alarm in local.alarms : aws_cloudwatch_metric_alarm.pipeline[key].alarm_name => alarm.slack },
    { for key, alarm in local.sync_alarms : aws_cloudwatch_metric_alarm.sync[key].alarm_name => alarm.slack }
  )
}

# 시뮬레이터 → IoT Core 수신 끊김. 메시지가 없으면 지표 데이터도 생기지 않으므로 데이터 없음도 끊김으로 본다.
# 2026-12-07~14 10분 합계 최소값은 314건(1분 중앙값 8,900건)이었다.
resource "aws_cloudwatch_metric_alarm" "iot_input_stopped" {
  alarm_name          = "${var.name_prefix}-iot-input-stopped"
  alarm_description   = "${local.loss_alarm_slack.iot_input_stopped.summary}. ${local.loss_alarm_slack.iot_input_stopped.action}."
  namespace           = "AWS/IoT"
  metric_name         = "TopicMatch"
  dimensions          = { RuleName = var.iot_rule_name }
  statistic           = "Sum"
  period              = 600
  evaluation_periods  = 1
  datapoints_to_alarm = 1
  threshold           = var.iot_input_min_per_10min
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"

  alarm_actions = concat([aws_sns_topic.data_pipeline_alarms.arn], var.alarm_action_arns)
  ok_actions    = concat([aws_sns_topic.data_pipeline_alarms.arn], var.alarm_action_arns)
}

# IoT → 처리 Lambda 유실. 1시간 동안 Lambda 호출이 IoT 수신보다 기준(%) 이상 적으면 울린다.
# Lambda 재시도로 호출이 더 많아지는 쪽은 유실이 아니므로 보지 않는다(재시도를 다 쓴 건은 processing_async_dropped).
# 수신이 적은 시간에는 몇 건 차이로 비율이 크게 흔들리므로 1,000건 미만이면 0으로 둔다(평소 시간당 최소 약 6,000건).
resource "aws_cloudwatch_metric_alarm" "iot_to_lambda_loss" {
  alarm_name          = "${var.name_prefix}-iot-to-lambda-loss"
  alarm_description   = "${local.loss_alarm_slack.iot_to_lambda_loss.summary}. ${local.loss_alarm_slack.iot_to_lambda_loss.action}."
  evaluation_periods  = 1
  datapoints_to_alarm = 1
  threshold           = var.iot_to_lambda_loss_percent
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  metric_query {
    id          = "loss_percent"
    expression  = "IF(iot > 1000, (iot - lambda) / iot * 100, 0)"
    label       = "IoT 대비 Lambda 호출 부족 비율(%)"
    return_data = true
  }

  metric_query {
    id = "iot"
    metric {
      namespace   = "AWS/IoT"
      metric_name = "TopicMatch"
      dimensions  = { RuleName = var.iot_rule_name }
      stat        = "Sum"
      period      = 3600
    }
  }

  metric_query {
    id = "lambda"
    metric {
      namespace   = "AWS/Lambda"
      metric_name = "Invocations"
      dimensions  = { FunctionName = var.processing_function_name }
      stat        = "Sum"
      period      = 3600
    }
  }

  alarm_actions = concat([aws_sns_topic.data_pipeline_alarms.arn], var.alarm_action_arns)
  ok_actions    = concat([aws_sns_topic.data_pipeline_alarms.arn], var.alarm_action_arns)
}
