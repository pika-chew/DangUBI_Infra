resource "aws_cognito_resource_server" "customer_scores" {
  identifier   = "customer-scores"
  name         = "Customer Score API"
  user_pool_id = aws_cognito_user_pool.customers.id

  # Cognito는 액세스 토큰에 이 권한을 customer-scores/read로 표시합니다.
  scope {
    scope_name        = "read"
    scope_description = "로그인한 고객의 본인 점수 조회"
  }
}
