resource "aws_sqs_queue" "user_events" {
  # 환경 접두사가 없는 큐 이름은 서울 개발 계정에서만 사용합니다.
  count = var.user_events_queue_enabled ? 1 : 0

  name                        = "user-events.fifo"
  fifo_queue                  = true
  content_based_deduplication = true
  message_retention_seconds   = 1209600 # 14일
  receive_wait_time_seconds   = 20
  visibility_timeout_seconds  = 120
  sqs_managed_sse_enabled     = true
}
