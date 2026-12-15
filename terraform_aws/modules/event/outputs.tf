output "user_events_queue_url" {
  description = "Sync가 사용자 이벤트를 수신할 FIFO 큐 URL"
  value       = one(aws_sqs_queue.user_events[*].url)
}

output "user_events_queue_arn" {
  description = "사용자 이벤트 FIFO 큐의 IAM 리소스 ARN"
  value       = one(aws_sqs_queue.user_events[*].arn)
}

output "user_events_queue_name" {
  description = "사용자 이벤트 FIFO 큐 이름(CloudWatch 지표 차원)"
  value       = one(aws_sqs_queue.user_events[*].name)
}

output "user_events_dlq_name" {
  description = "사용자 이벤트 DLQ 이름(CloudWatch 지표 차원)"
  value       = one(aws_sqs_queue.user_events_dlq[*].name)
}

output "event_ecr_repository_url" {
  description = "Event Lambda 이미지용 ECR 저장소 URL"
  value       = one(aws_ecr_repository.event[*].repository_url)
}

output "post_confirmation" {
  description = "고객 User Pool의 가입 확인 트리거 설정"
  value = contains(keys(aws_lambda_function.event), "post-confirmation") ? {
    lambda_arn = aws_lambda_function.event["post-confirmation"].arn
  } : null

  # User Pool에 트리거를 연결하기 전에 해당 풀의 호출 권한을 적용합니다.
  depends_on = [aws_lambda_permission.event_post_confirmation]
}

output "vehicle_registration_scopes" {
  description = "고객 웹 앱 클라이언트에 추가할 차량 등록 OAuth 스코프"
  value       = flatten(aws_cognito_resource_server.customer_vehicles[*].scope_identifiers)
}
