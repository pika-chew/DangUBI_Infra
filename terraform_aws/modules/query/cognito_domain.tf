resource "aws_cognito_user_pool_domain" "customer_web" {
  domain       = "${var.name_prefix}-${var.aws_account_id}-auth"
  user_pool_id = aws_cognito_user_pool.customers.id

  # Lite 플랜에서 지원하는 기본 호스팅 로그인 화면을 사용합니다.
  managed_login_version = 1

  depends_on = [aws_cognito_user_pool_client.customer_web]
}
