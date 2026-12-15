# 파이프라인 오류·지연 알람. 모두 data-pipeline 토픽으로 게시해 알림 Lambda가 Slack data-pipeline 채널로 보낸다.
# slack: 알림 Lambda가 Slack 메시지를 만들 때 쓰는 값. 알람 설명(alarm_description)도 summary와 action으로 만든다.
#   service는 메시지 맨 위 줄, title은 부제목, target은 메타 줄에 보이는 리소스 이름이다.
#   log_group이 있으면 링크가 해당 로그 그룹의 Logs Insights(로그 보기)로, 없으면 알람 페이지(알람 보기)로 간다.
#   critical은 데이터가 사라져 되찾을 수 없는 경우(이벤트 폐기·보관 실패)만 쓴다.
#   send_resolved = false는 1분 건수를 세는 알람이다. 다음 1분에 바로 OK가 되므로 해결 메시지를 보내지 않는다.
#   value_scale은 지표 값을 표시 단위로 바꿀 때 나누는 값이다(밀리초 → 초).
locals {
  alarms = {
    firehose_write_throttled = {
      namespace   = "AWS/Firehose"
      metric_name = "ThrottledRecords"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { DeliveryStreamName = var.firehose_stream_name }
      slack = {
        service       = "Firehose"
        title         = "Firehose 쓰기 제한"
        severity      = "warning"
        summary       = "처리량 한도에 걸려 Firehose가 레코드를 거부했습니다"
        action        = "Firehose 처리량 한도와 Lambda 재시도 확인"
        target        = var.firehose_stream_name
        log_group     = null
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
    firehose_delivery_errors = {
      namespace   = "UBI/${var.name_prefix}"
      metric_name = "FirehoseDeliveryErrorLogs"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = {}
      slack = {
        service       = "Firehose"
        title         = "Firehose S3 전달 오류"
        severity      = "warning"
        summary       = "Firehose가 S3에 쓰는 중 오류가 났습니다"
        action        = "전달 오류 로그에서 S3 권한·버킷 상태 확인"
        target        = var.firehose_stream_name
        log_group     = var.firehose_log_group_name
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
    firehose_delivery_delayed = {
      namespace   = "AWS/Firehose"
      metric_name = "DeliveryToS3.DataFreshness"
      statistic   = "Maximum"
      period      = 60
      evaluations = 3
      threshold   = var.firehose_freshness_threshold_seconds
      dimensions  = { DeliveryStreamName = var.firehose_stream_name }
      slack = {
        service       = "Firehose"
        title         = "Firehose S3 전달 지연"
        severity      = "warning"
        summary       = "S3에 전달되지 않은 데이터가 ${var.firehose_freshness_threshold_seconds / 60}분 넘게 쌓여 있습니다"
        action        = "S3 전달 오류 알람과 전달 로그 확인"
        target        = var.firehose_stream_name
        log_group     = null
        value_label   = ""
        unit          = "초"
        value_scale   = 1
        send_resolved = true
      }
    }
    processing_async_old = {
      namespace   = "AWS/Lambda"
      metric_name = "AsyncEventAge"
      statistic   = "Maximum"
      period      = 60
      evaluations = 3
      threshold   = 300000 # 밀리초, 5분
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        service       = "Lambda"
        title         = "Lambda 이벤트 대기 지연"
        severity      = "warning"
        summary       = "비동기 이벤트가 5분 넘게 처리되지 못하고 있습니다"
        action        = "Lambda 오류·호출 제한 알람과 동시 실행 수 확인"
        target        = var.processing_function_name
        log_group     = null
        value_label   = ""
        unit          = "초"
        value_scale   = 1000
        send_resolved = true
      }
    }
    processing_async_dropped = {
      namespace   = "AWS/Lambda"
      metric_name = "AsyncEventsDropped"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        service       = "Lambda"
        title         = "Lambda 이벤트 폐기"
        severity      = "critical"
        summary       = "비동기 이벤트가 재시도를 모두 소진해 버려졌습니다"
        action        = "실패 보관 S3에서 이벤트 확인 후 재처리"
        target        = var.processing_function_name
        log_group     = null
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
    ingestion_queue_old = {
      namespace   = "AWS/SQS"
      metric_name = "ApproximateAgeOfOldestMessage"
      statistic   = "Maximum"
      period      = 60
      evaluations = 3
      threshold   = var.queue_age_threshold_seconds
      dimensions  = { QueueName = var.queue_name }
      slack = {
        service       = "SQS"
        title         = "SQS 적체 (수집 워커 지연)"
        severity      = "warning"
        summary       = "SQS에 ${var.queue_age_threshold_seconds / 60}분 넘게 대기하는 메시지가 있습니다"
        action        = "프라이빗 수집 워커 Pod 상태·로그 확인"
        target        = var.queue_name
        log_group     = null
        value_label   = ""
        unit          = "초"
        value_scale   = 1
        send_resolved = true
      }
    }
    ingestion_dlq_not_empty = {
      namespace   = "AWS/SQS"
      metric_name = "ApproximateNumberOfMessagesVisible"
      statistic   = "Maximum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { QueueName = var.dlq_name }
      slack = {
        service       = "SQS"
        title         = "수집 DLQ 적재"
        severity      = "warning"
        summary       = "수집 워커가 여러 번 실패한 메시지가 DLQ로 옮겨졌습니다"
        action        = "Collector 로그로 원인 확인 후 DLQ 재처리(redrive)"
        target        = var.dlq_name
        log_group     = null
        value_label   = ""
        unit          = "건"
        value_scale   = 1
        send_resolved = true
      }
    }
    processing_errors = {
      namespace   = "AWS/Lambda"
      metric_name = "Errors"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        service       = "Lambda"
        title         = "전처리 Lambda 오류"
        severity      = "warning"
        summary       = "전처리 Lambda에서 예외나 타임아웃이 발생했습니다"
        action        = "Lambda 로그에서 오류 확인"
        target        = var.processing_function_name
        log_group     = var.processing_log_group_name
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
    processing_throttled = {
      namespace   = "AWS/Lambda"
      metric_name = "Throttles"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        service       = "Lambda"
        title         = "전처리 Lambda 호출 제한"
        severity      = "warning"
        summary       = "동시 실행 한도에 걸려 호출이 제한됐습니다"
        action        = "계정 동시 실행 한도와 다른 Lambda 사용량 확인"
        target        = var.processing_function_name
        log_group     = null
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
    processing_record_failures = {
      namespace   = "UBI/${var.name_prefix}"
      metric_name = "ProcessingFailedRecords"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = {}
      slack = {
        service       = "Lambda"
        title         = "전처리 레코드 실패"
        severity      = "warning"
        summary       = "전처리 중 일부 레코드 처리에 실패했습니다"
        action        = "Lambda 로그의 `processing_summary` 실패 내역 확인"
        target        = var.processing_function_name
        log_group     = var.processing_log_group_name
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
    processing_failure_delivery_failed = {
      namespace   = "AWS/Lambda"
      metric_name = "DestinationDeliveryFailures"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        service       = "Lambda"
        title         = "실패 이벤트 보관 실패"
        severity      = "critical"
        summary       = "버려진 이벤트를 S3 실패 보관함에도 저장하지 못했습니다"
        action        = "Lambda 역할의 S3 권한과 보관 버킷 확인, 유실 시간대 기록"
        target        = var.processing_function_name
        log_group     = null
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
    iot_json_parse_errors = {
      namespace   = "AWS/IoT"
      metric_name = "ParseError"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { RuleName = var.iot_rule_name }
      slack = {
        service       = "IoT Core"
        title         = "IoT JSON 파싱 오류"
        severity      = "warning"
        summary       = "IoT 규칙이 메시지를 JSON으로 읽지 못했습니다"
        action        = "시뮬레이터가 보내는 메시지 형식 확인"
        target        = var.iot_rule_name
        log_group     = null
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
    iot_rule_errors = {
      namespace   = "UBI/${var.name_prefix}"
      metric_name = "IotRuleErrors"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = {}
      slack = {
        service       = "IoT Core"
        title         = "IoT → Lambda 전달 오류"
        severity      = "warning"
        summary       = "IoT 규칙이 Lambda 호출에 실패했습니다"
        action        = "IoT 규칙 오류 로그에서 실패 원인 확인"
        target        = var.iot_rule_name
        log_group     = var.iot_error_log_group_name
        value_label   = "최근 1분"
        unit          = "건"
        value_scale   = 1
        send_resolved = false
      }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "pipeline" {
  for_each = local.alarms

  alarm_name          = "${var.name_prefix}-${replace(each.key, "_", "-")}"
  alarm_description   = "${each.value.slack.summary}. ${replace(each.value.slack.action, "`", "")}."
  namespace           = each.value.namespace
  metric_name         = each.value.metric_name
  statistic           = each.value.statistic
  period              = each.value.period
  evaluation_periods  = each.value.evaluations
  datapoints_to_alarm = each.value.evaluations
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanThreshold"
  dimensions          = each.value.dimensions
  treat_missing_data  = "notBreaching"

  alarm_actions = concat([aws_sns_topic.data_pipeline_alarms.arn], var.alarm_action_arns)
  ok_actions    = concat([aws_sns_topic.data_pipeline_alarms.arn], var.alarm_action_arns)
}
