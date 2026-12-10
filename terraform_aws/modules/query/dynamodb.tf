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

resource "aws_dynamodb_table" "customer_scores_v2" {
  #checkov:skip=CKV_AWS_119:가명 조회 모델은 AWS 관리형 DynamoDB KMS 키를 사용합니다.
  # 기존 단일 키 테이블의 삭제나 교체 없이 Sync의 복합 키를 도입합니다.
  name                        = "${var.name_prefix}-customer-scores-v2"
  billing_mode                = "PAY_PER_REQUEST"
  deletion_protection_enabled = true
  hash_key                    = "pk"
  range_key                   = "sk"

  attribute {
    name = "pk"
    type = "S"
  }

  attribute {
    name = "sk"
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
