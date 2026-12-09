resource "aws_dynamodb_table" "customer_scores" {
  #checkov:skip=CKV_AWS_119:가명 고객 점수 테이블은 AWS 관리형 DynamoDB KMS 키를 사용합니다.
  name                        = "${var.name_prefix}-customer-scores"
  billing_mode                = "PAY_PER_REQUEST"
  deletion_protection_enabled = true
  hash_key                    = "public_id"

  # 항목마다 고객 한 명의 최신 점수, 버전, 갱신 시각(updated_at)을 저장합니다.
  attribute {
    name = "public_id"
    type = "S"
  }

  server_side_encryption {
    enabled = true
  }

  point_in_time_recovery {
    enabled                 = true
    recovery_period_in_days = 35
  }
}
