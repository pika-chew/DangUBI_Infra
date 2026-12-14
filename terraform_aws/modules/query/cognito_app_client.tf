resource "aws_cognito_user_pool_client" "customer_web" {
  name         = "${var.name_prefix}-customer-web"
  user_pool_id = aws_cognito_user_pool.customers.id

  # 웹 브라우저는 시크릿 없이 Authorization Code와 PKCE를 사용합니다.
  generate_secret                      = false
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]

  allowed_oauth_scopes = concat(
    ["openid", one(aws_cognito_resource_server.customer_scores.scope_identifiers)],
    var.vehicle_registration_scopes,
  )

  supported_identity_providers = ["COGNITO"]
  callback_urls                = concat([var.customer_web_urls.callback_url], [for web in var.customer_web_hosting[*] : "${web.origin}/auth/callback"])
  logout_urls                  = concat([var.customer_web_urls.logout_url], [for web in var.customer_web_hosting[*] : "${web.origin}/"])

  prevent_user_existence_errors = "ENABLED"
  read_attributes               = ["email", "email_verified"]
  write_attributes              = ["email"]

  # Lite에서도 웹은 OAuth 토큰 엔드포인트에서 기존 리프레시 토큰으로 갱신할 수 있습니다.
  explicit_auth_flows     = ["ALLOW_USER_SRP_AUTH"]
  enable_token_revocation = true
  access_token_validity   = 15
  id_token_validity       = 15
  refresh_token_validity  = 3650

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
}
