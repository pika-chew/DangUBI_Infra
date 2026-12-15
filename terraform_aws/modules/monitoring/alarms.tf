# 파이프라인 오류·지연 알람. 모두 data-pipeline 토픽으로 게시해 알림 Lambda가 Slack data-pipeline 채널로 보낸다.
# slack: 알림 Lambda가 쓰는 제목·심각도·값 표시.
#   critical은 데이터가 사라져 되찾을 수 없는 경우(이벤트 폐기·보관 실패)만 쓴다.
#   send_resolved = false는 1분 건수를 세는 알람이다. 다음 1분에 바로 OK가 되므로 해결 메시지를 보내지 않는다.
#   value_scale은 지표 값을 표시 단위로 바꿀 때 나누는 값이다(밀리초 → 초).
locals {
  alarms = {
    firehose_write_throttled = {
      description = "Firehose 쓰기 제한 발생. Lambda 재시도와 스트림 수신 처리량을 확인하세요."
      namespace   = "AWS/Firehose"
      metric_name = "ThrottledRecords"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { DeliveryStreamName = var.firehose_stream_name }
      slack = {
        title = "Firehose 쓰기 제한", severity = "warning", value_label = "최근 1분 제한 레코드", unit = "건", send_resolved = false
      }
    }
    firehose_delivery_errors = {
      description = "Firehose 전달 오류 로그가 기록됐습니다. S3 접근 권한과 전달 로그를 확인하세요."
      namespace   = "UBI/${var.name_prefix}"
      metric_name = "FirehoseDeliveryErrorLogs"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = {}
      slack = {
        title = "Firehose S3 전달 오류", severity = "warning", value_label = "최근 1분 오류 로그", unit = "건", send_resolved = false
      }
    }
    firehose_delivery_delayed = {
      description = "Firehose의 S3 미전달 데이터가 지연되고 있습니다. 전달 로그와 S3 상태를 확인하세요."
      namespace   = "AWS/Firehose"
      metric_name = "DeliveryToS3.DataFreshness"
      statistic   = "Maximum"
      period      = 60
      evaluations = 3
      threshold   = var.firehose_freshness_threshold_seconds
      dimensions  = { DeliveryStreamName = var.firehose_stream_name }
      slack = {
        title = "Firehose S3 전달 지연", severity = "warning", value_label = "미전달 데이터 나이", unit = "초", send_resolved = true
      }
    }
    processing_async_old = {
      description = "Lambda 비동기 이벤트 대기가 5분을 넘었습니다. 함수 오류와 호출 제한을 확인하세요."
      namespace   = "AWS/Lambda"
      metric_name = "AsyncEventAge"
      statistic   = "Maximum"
      period      = 60
      evaluations = 3
      threshold   = 300000 # 밀리초, 5분
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        title = "Lambda 이벤트 대기 지연", severity = "warning", value_label = "가장 오래 대기한 이벤트", unit = "초", value_scale = 1000, send_resolved = true
      }
    }
    processing_async_dropped = {
      description = "Lambda 비동기 이벤트가 만료되거나 재시도를 소진했습니다. 실패 보관 S3를 확인하세요."
      namespace   = "AWS/Lambda"
      metric_name = "AsyncEventsDropped"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        title = "Lambda 이벤트 폐기", severity = "critical", value_label = "최근 1분 폐기", unit = "건", send_resolved = false
      }
    }
    ingestion_queue_old = {
      description = "SQS에 ${var.queue_age_threshold_seconds / 60}분 넘게 대기하는 메시지가 있습니다. 프라이빗 수집 워커를 확인하세요."
      namespace   = "AWS/SQS"
      metric_name = "ApproximateAgeOfOldestMessage"
      statistic   = "Maximum"
      period      = 60
      evaluations = 3
      threshold   = var.queue_age_threshold_seconds
      dimensions  = { QueueName = var.queue_name }
      slack = {
        title = "SQS 적체 (수집 워커 지연)", severity = "warning", value_label = "가장 오래된 메시지", unit = "초", send_resolved = true
      }
    }
    ingestion_dlq_not_empty = {
      description = "수집 워커용 SQS DLQ에 메시지가 있습니다. 원인을 확인한 후 재처리하세요."
      namespace   = "AWS/SQS"
      metric_name = "ApproximateNumberOfMessagesVisible"
      statistic   = "Maximum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { QueueName = var.dlq_name }
      slack = {
        title = "수집 DLQ 적재", severity = "warning", value_label = "DLQ 메시지", unit = "건", send_resolved = true
      }
    }
    processing_errors = {
      description = "처리 Lambda의 예외 또는 타임아웃 발생. Lambda 로그를 확인하세요."
      namespace   = "AWS/Lambda"
      metric_name = "Errors"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        title = "전처리 Lambda 오류", severity = "warning", value_label = "최근 1분 오류", unit = "건", send_resolved = false
      }
    }
    processing_throttled = {
      description = "처리 Lambda 호출 제한 발생. 계정 동시 실행 한도를 확인하세요."
      namespace   = "AWS/Lambda"
      metric_name = "Throttles"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        title = "전처리 Lambda 호출 제한", severity = "warning", value_label = "최근 1분 호출 제한", unit = "건", send_resolved = false
      }
    }
    processing_record_failures = {
      description = "전처리 로그에 레코드 실패가 기록됐습니다. 함수 로그와 실패 보관 이벤트를 확인하세요."
      namespace   = "UBI/${var.name_prefix}"
      metric_name = "ProcessingFailedRecords"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = {}
      slack = {
        title = "전처리 레코드 실패", severity = "warning", value_label = "최근 1분 실패 레코드", unit = "건", send_resolved = false
      }
    }
    processing_failure_delivery_failed = {
      description = "Lambda가 재시도 소진 이벤트를 S3 실패 목적지에 보관하지 못했습니다."
      namespace   = "AWS/Lambda"
      metric_name = "DestinationDeliveryFailures"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { FunctionName = var.processing_function_name }
      slack = {
        title = "실패 이벤트 보관 실패", severity = "critical", value_label = "최근 1분 보관 실패", unit = "건", send_resolved = false
      }
    }
    iot_json_parse_errors = {
      description = "IoT 규칙에서 JSON 파싱 오류가 발생했습니다. 생산자의 메시지 형식을 확인하세요."
      namespace   = "AWS/IoT"
      metric_name = "ParseError"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = { RuleName = var.iot_rule_name }
      slack = {
        title = "IoT JSON 파싱 오류", severity = "warning", value_label = "최근 1분 파싱 오류", unit = "건", send_resolved = false
      }
    }
    iot_rule_errors = {
      description = "IoT → Lambda 호출 전달 오류가 기록됐습니다. IoT 규칙 오류 로그를 확인하세요."
      namespace   = "UBI/${var.name_prefix}"
      metric_name = "IotRuleErrors"
      statistic   = "Sum"
      period      = 60
      evaluations = 1
      threshold   = 0
      dimensions  = {}
      slack = {
        title = "IoT → Lambda 전달 오류", severity = "warning", value_label = "최근 1분 오류 로그", unit = "건", send_resolved = false
      }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "pipeline" {
  for_each = local.alarms

  alarm_name          = "${var.name_prefix}-${replace(each.key, "_", "-")}"
  alarm_description   = each.value.description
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
