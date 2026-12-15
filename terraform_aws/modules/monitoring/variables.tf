variable "name_prefix" {
  type        = string
  description = "프로젝트·환경 이름 접두사"
}

variable "aws_region" {
  type        = string
  description = "관측 대상 리전"
}

variable "queue_name" {
  type        = string
  description = "수집 큐 이름"
}

variable "dlq_name" {
  type        = string
  description = "수집 워커용 SQS DLQ 이름"
}

variable "queue_age_threshold_seconds" {
  type        = number
  description = "수집 큐 메시지 나이의 경보 임계값"
}

variable "log_retention_days" {
  type        = number
  description = "알림 Lambda 로그 보관 기간(일)"
}

variable "alarm_action_arns" {
  type        = list(string)
  description = "모듈이 만드는 알람 토픽 외에 추가로 알림을 보낼 SNS 토픽 등의 ARN"
  default     = []
}

variable "processing_function_name" {
  description = "IoT 메시지를 가공해 Firehose로 전달하는 서비스 Lambda 이름"
  type        = string
}

variable "processing_log_group_name" {
  description = "처리 Lambda 로그 그룹"
  type        = string
}

variable "iot_rule_name" {
  description = "IoT Core의 서비스 Lambda 호출 규칙 이름"
  type        = string
}

variable "iot_error_log_group_name" {
  description = "IoT 규칙 오류 로그 그룹"
  type        = string
}

variable "firehose_stream_name" {
  description = "운영 가공 데이터를 S3로 전달하는 Firehose 스트림 이름"
  type        = string
}

variable "firehose_log_group_name" {
  description = "운영 Firehose 전달 오류 로그 그룹. 로그 저장소는 delivery 모듈에서 생성"
  type        = string
}

variable "firehose_freshness_threshold_seconds" {
  description = "Firehose S3 전달 데이터 지연의 경보 임계값(초)"
  type        = number

  validation {
    condition     = var.firehose_freshness_threshold_seconds > 0 && floor(var.firehose_freshness_threshold_seconds) == var.firehose_freshness_threshold_seconds
    error_message = "Firehose 지연 경보 임계값은 양의 정수(초)여야 합니다."
  }
}

variable "iot_input_min_per_10min" {
  description = "IoT Core 수신 끊김 경보 기준. 10분 수신이 이보다 적으면 울린다 (2026-12-07~14 10분 최소 314건)"
  type        = number
  default     = 50

  validation {
    condition     = var.iot_input_min_per_10min > 0
    error_message = "수신 끊김 기준은 0보다 커야 합니다."
  }
}

variable "iot_to_lambda_loss_percent" {
  description = "IoT → 처리 Lambda 유실 경보 기준(%). 1시간 동안 Lambda 호출이 IoT 수신보다 이 비율 이상 적으면 울린다 (평소 ±0.09%)"
  type        = number
  default     = 1

  validation {
    condition     = var.iot_to_lambda_loss_percent > 0 && var.iot_to_lambda_loss_percent < 100
    error_message = "유실 경보 기준은 0보다 크고 100보다 작은 비율이어야 합니다."
  }
}

variable "sync" {
  description = "Sync 알람 대상. heartbeat 네임스페이스(DangUBI_Sync의 SYNC_CLOUDWATCH_NAMESPACE)와 사용자 이벤트 큐·DLQ 이름. null이면 Sync 알람을 만들지 않는다"
  type = object({
    cloudwatch_namespace   = string
    user_events_queue_name = string
    user_events_dlq_name   = string
  })
  default = null
}

variable "customer_query_metrics" {
  description = "고객 조회 지표에 사용할 Cognito, HTTP API, Lambda, DynamoDB 식별자"
  type = object({
    user_pool_id  = string
    app_client_id = string
    api_id        = string
    function_name = string
    table_name    = string
  })
  default = null
}
