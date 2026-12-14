output "processing_repository_url" {
  description = "Java Lambda 이미지 업로드용 ECR 주소"
  value       = module.processing.repository_url
}

output "processing_repository_name" {
  description = "Java Lambda 이미지 업로드용 ECR 저장소 이름"
  value       = module.processing.repository_name
}

output "processed_bucket_name" {
  description = "Firehose 가공 결과를 보관하는 S3 버킷 이름"
  value       = module.delivery.processed_bucket_name
}

output "raw_bucket_name" {
  description = "원본 데이터를 보관할 S3 버킷 이름"
  value       = module.archive.bucket_name
}

output "customer_score_table_name" {
  description = "고객 점수 조회용 DynamoDB 테이블 이름"
  value       = module.query.customer_score_table_name
}

output "customer_score_table_arn" {
  description = "고객 점수 조회용 DynamoDB 테이블 ARN"
  value       = module.query.customer_score_table_arn
}

output "customer_user_pool_id" {
  description = "고객 로그인용 Cognito 사용자 풀 ID"
  value       = module.query.customer_user_pool_id
}

output "customer_score_read_scope" {
  description = "고객 점수 조회에 필요한 Cognito OAuth 스코프"
  value       = module.query.customer_score_read_scope
}

output "customer_app_client_id" {
  description = "고객 웹 로그인용 Cognito 앱 클라이언트 ID"
  value       = module.query.customer_app_client_id
}

output "customer_auth_url" {
  description = "고객 웹 로그인에 사용하는 Cognito OAuth 기본 URL"
  value       = module.query.customer_auth_url
}

output "customer_query_api_url" {
  description = "고객 점수 조회용 HTTP API 기본 URL"
  value       = module.query.customer_query_api_url
}

output "customer_web_hosting_url" {
  description = "Amplify Hosting에 배포하는 고객 웹 기본 주소"
  value       = one(local.customer_web_hosting[*].origin)
}

output "customer_score_query_repository_url" {
  description = "Jenkins에서 고객 점수 조회 Lambda 이미지를 업로드할 ECR 주소"
  value       = module.query.customer_score_query_repository_url
}

output "cloudwatch_dashboard_name" {
  description = "파이프라인 CloudWatch 대시보드 이름"
  value       = module.monitoring.dashboard_name
}

output "cloudwatch_alarm_names" {
  description = "생성된 CloudWatch 알람 이름"
  value       = module.monitoring.alarm_names
}

output "cloudwatch_alarm_topic_arn" {
  description = "콘솔 Slack 채널 설정에서 구독할 알람 SNS 토픽 ARN"
  value       = module.monitoring.alarm_topic_arn
}

output "chatbot_role_arn" {
  description = "콘솔 Slack 채널 설정에서 선택할 IAM 역할 ARN"
  value       = module.monitoring.chatbot_role_arn
}

output "ingestion_queue_url" {
  description = "프라이빗 클라우드 수집 워커가 사용할 SQS URL"
  value       = module.delivery.queue_url
}

output "ingestion_queue_arn" {
  description = "S3 객체 알림을 수신하는 수집 큐 ARN"
  value       = module.delivery.queue_arn
}

output "ingestion_dlq_url" {
  description = "처리 실패 메시지가 모이는 DLQ URL"
  value       = module.delivery.dlq_url
}

output "user_events_queue_url" {
  description = "Sync의 SYNC_USER_EVENTS_QUEUE_URL에 설정할 사용자 이벤트 FIFO 큐 URL"
  value       = module.event.user_events_queue_url
}

output "user_events_queue_arn" {
  description = "이벤트 발행 주체와 Sync의 IAM 정책에 사용할 사용자 이벤트 FIFO 큐 ARN"
  value       = module.event.user_events_queue_arn
}

output "processing_function_name" {
  description = "IoT 메시지를 가공해 Firehose로 전달하는 서비스 Lambda 이름"
  value       = module.processing.function_name
}

output "processing_log_group" {
  description = "전처리 Lambda 로그 그룹"
  value       = module.processing.function_log_group_name
}

output "processing_ci_function_name" {
  description = "Jenkins 검증용 Lambda 이름"
  value       = module.processing.ci_function_name
}

output "processing_ci_function_arn" {
  description = "Jenkins 검증용 Lambda ARN"
  value       = module.processing.ci_function_arn
}

output "processing_ci_log_group" {
  description = "Jenkins 검증용 Lambda 로그 그룹"
  value       = module.processing.ci_function_log_group_name
}

output "processing_firehose_stream_name" {
  description = "서비스 Lambda용 Firehose 이름"
  value       = module.delivery.firehose_stream_name
}

output "processing_firehose_stream_arn" {
  description = "서비스 Firehose 쓰기 권한 범위를 제한할 ARN"
  value       = module.delivery.firehose_stream_arn
}

output "processing_firehose_log_group" {
  description = "서비스 Firehose의 S3 전달 오류 로그 그룹"
  value       = module.delivery.firehose_log_group_name
}

output "processing_ci_firehose_stream_name" {
  description = "CI Lambda용 테스트 Firehose 이름"
  value       = module.delivery.ci_firehose_stream_name
}

output "processing_ci_firehose_stream_arn" {
  description = "CI Firehose 쓰기 권한 범위를 제한할 ARN"
  value       = module.delivery.ci_firehose_stream_arn
}

output "processing_ci_firehose_log_group" {
  description = "CI Firehose의 S3 전달 오류 로그 그룹"
  value       = module.delivery.ci_firehose_log_group_name
}

output "s3_queue_notifications_enabled" {
  description = "Terraform에서 관리하는 서비스 S3 알림의 생성 여부"
  value       = module.delivery.s3_queue_notifications_enabled
}

output "iot_device_connections" {
  description = "이전 차량 테스트의 MQTT 접속 정보. 테스트 토픽의 발행 권한은 제거됩니다."
  value       = module.ingestion.iot_device_connections
}

output "iot_device_certificates" {
  description = "내보내기 스크립트가 저장할 공개 클라이언트 인증서 PEM"
  value       = module.ingestion.iot_device_certificates
  sensitive   = true
}

output "iot_rule_name" {
  description = "IoT Core의 메시지 전달 규칙 이름"
  value       = module.ingestion.iot_rule_name
}

output "iot_error_log_group" {
  description = "IoT 규칙 오류 로그 그룹"
  value       = module.ingestion.iot_error_log_group_name
}

output "event_ecr_repository_url" {
  description = "Event Lambda 이미지용 ECR 저장소 URL"
  value       = module.event.event_ecr_repository_url
}
