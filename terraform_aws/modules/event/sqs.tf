# Sync가 처리하지 못한 사용자 이벤트를 보관하는 DLQ. FIFO 큐의 DLQ는 FIFO여야 한다.
# 형식 오류 메시지는 Sync가 지우지 않으므로, DLQ가 없으면 같은 사용자의 다음 메시지가 그 뒤에 계속 막힌다.
resource "aws_sqs_queue" "user_events_dlq" {
  count = var.enabled ? 1 : 0

  name                      = "user-events-dlq.fifo"
  fifo_queue                = true
  message_retention_seconds = 1209600 # 14일
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "user_events" {
  # 환경 접두사가 없는 큐 이름은 서울 개발 계정에서만 사용합니다.
  count = var.enabled ? 1 : 0

  name                        = "user-events.fifo"
  fifo_queue                  = true
  content_based_deduplication = true
  message_retention_seconds   = 1209600 # 14일
  receive_wait_time_seconds   = 20
  visibility_timeout_seconds  = 120
  sqs_managed_sse_enabled     = true

  # 5번 받고도 지워지지 않으면 DLQ로 옮긴다(DangUBI_Sync README 메시지 계약).
  # Sync는 DB 오류 같은 일시적 실패도 지우지 않으므로, Sync가 떠 있는 채로 DB가 약 10분(가시성 120초 x 5) 넘게
  # 내려가 있으면 정상 메시지도 DLQ로 간다. DLQ 알람을 보고 원인을 고친 뒤 재처리(redrive)한다.
  redrive_policy = jsonencode({
    deadLetterTargetArn = one(aws_sqs_queue.user_events_dlq[*].arn)
    maxReceiveCount     = 5
  })
}
