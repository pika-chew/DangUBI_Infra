# Sync(프라이빗 outbox → DynamoDB, user-events.fifo → PostgreSQL) 알람.
# AWS에서 판단하므로 프라이빗·모니터링 VM이 멈춰도 울린다. data-pipeline 토픽으로 게시한다.
#
# Sync는 1분마다 DangUBI/Sync 네임스페이스(차원 없음)로 Heartbeat=1과 outbox 지표를 보낸다(DangUBI_Sync internal/stats/heartbeat.go).
# DB에 닿지 못해 지표가 오래되면 아예 보내지 않으므로, Heartbeat 데이터 없음 = 파드·노드·DB·네트워크 중 하나가 멈춤이다.
# outbox 지표는 Heartbeat와 같이 오므로, 데이터 없음은 Heartbeat 알람에 맡기고 여기서는 판단하지 않는다(ignore).
# 정상으로 보면(notBreaching) 울리던 outbox 알람이 Sync가 죽는 순간 "해결"로 바뀌고, 복구 뒤 다시 울린다.
locals {
  sync_alarms = var.sync == null ? {} : {
    sync_heartbeat_missing = {
      namespace          = var.sync.cloudwatch_namespace
      metric_name        = "Heartbeat"
      dimensions         = {}
      statistic          = "Sum"
      evaluations        = 5
      threshold          = 1
      comparison         = "LessThanThreshold"
      treat_missing_data = "breaching"
      slack = {
        service       = "Sync"
        title         = "Sync heartbeat 끊김"
        severity      = "critical"
        summary       = "Sync heartbeat가 5분 동안 오지 않았습니다"
        action        = "Sync Pod·PostgreSQL·프라이빗 네트워크 상태 확인"
        target        = "dangubi-sync"
        log_group     = null
        value_label   = ""
        unit          = "건"
        value_scale   = 1
        send_resolved = true
      }
    }
    sync_outbox_failed = {
      namespace          = var.sync.cloudwatch_namespace
      metric_name        = "OutboxFailedRows"
      dimensions         = {}
      statistic          = "Maximum"
      evaluations        = 1
      threshold          = 0
      comparison         = "GreaterThanThreshold"
      treat_missing_data = "ignore"
      slack = {
        service       = "Sync"
        title         = "outbox 발행 실패"
        severity      = "warning"
        summary       = "DynamoDB 반영이 10번 실패해 FAILED가 된 outbox 행이 있습니다"
        action        = "Sync 로그로 원인을 고친 뒤 FAILED 행을 PENDING으로 되돌리기"
        target        = "outbox"
        log_group     = null
        value_label   = ""
        unit          = "건"
        value_scale   = 1
        send_resolved = true
      }
    }
    sync_outbox_delayed = {
      namespace          = var.sync.cloudwatch_namespace
      metric_name        = "OutboxOldestPendingAgeSeconds"
      dimensions         = {}
      statistic          = "Maximum"
      evaluations        = 1
      threshold          = 900 # 15분. 일시 오류 재시도(10초부터 두 배, 최대 10분)가 몇 번 겹쳐도 넘지 않는 값
      comparison         = "GreaterThanThreshold"
      treat_missing_data = "ignore"
      slack = {
        service       = "Sync"
        title         = "outbox 발행 지연"
        severity      = "warning"
        summary       = "15분 넘게 DynamoDB에 반영되지 않은 outbox 행이 있습니다"
        action        = "Sync 로그에서 DynamoDB 쓰기 오류 확인"
        target        = "outbox"
        log_group     = null
        value_label   = ""
        unit          = "분"
        value_scale   = 60
        send_resolved = true
      }
    }
    user_events_queue_old = {
      namespace          = "AWS/SQS"
      metric_name        = "ApproximateAgeOfOldestMessage"
      dimensions         = { QueueName = var.sync.user_events_queue_name }
      statistic          = "Maximum"
      evaluations        = 1
      threshold          = 300
      comparison         = "GreaterThanThreshold"
      treat_missing_data = "notBreaching"
      slack = {
        service       = "SQS"
        title         = "사용자 이벤트 적체"
        severity      = "warning"
        summary       = "가입·차량 등록 요청이 5분 넘게 처리되지 않고 있습니다"
        action        = "Sync Pod 상태와 사용자 이벤트 처리 로그 확인"
        target        = var.sync.user_events_queue_name
        log_group     = null
        value_label   = ""
        unit          = "초"
        value_scale   = 1
        send_resolved = true
      }
    }
    user_events_dlq_not_empty = {
      namespace          = "AWS/SQS"
      metric_name        = "ApproximateNumberOfMessagesVisible"
      dimensions         = { QueueName = var.sync.user_events_dlq_name }
      statistic          = "Maximum"
      evaluations        = 1
      threshold          = 0
      comparison         = "GreaterThanThreshold"
      treat_missing_data = "notBreaching"
      slack = {
        service       = "SQS"
        title         = "사용자 이벤트 DLQ 적재"
        severity      = "warning"
        summary       = "Sync가 처리하지 못한 가입·차량 등록 요청이 DLQ로 옮겨졌습니다"
        action        = "Sync 로그(malformed·retry)로 원인 확인 후 DLQ 재처리(redrive)"
        target        = var.sync.user_events_dlq_name
        log_group     = null
        value_label   = ""
        unit          = "건"
        value_scale   = 1
        send_resolved = true
      }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "sync" {
  for_each = local.sync_alarms

  alarm_name          = "${var.name_prefix}-${replace(each.key, "_", "-")}"
  alarm_description   = "${each.value.slack.summary}. ${each.value.slack.action}."
  namespace           = each.value.namespace
  metric_name         = each.value.metric_name
  dimensions          = each.value.dimensions
  statistic           = each.value.statistic
  period              = 60
  evaluation_periods  = each.value.evaluations
  datapoints_to_alarm = each.value.evaluations
  threshold           = each.value.threshold
  comparison_operator = each.value.comparison
  treat_missing_data  = each.value.treat_missing_data

  alarm_actions = concat([aws_sns_topic.data_pipeline_alarms.arn], var.alarm_action_arns)
  ok_actions    = concat([aws_sns_topic.data_pipeline_alarms.arn], var.alarm_action_arns)
}
