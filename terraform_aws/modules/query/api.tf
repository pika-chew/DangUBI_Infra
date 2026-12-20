resource "aws_apigatewayv2_api" "customer_query" {
  name          = "${var.name_prefix}-customer-query"
  description   = "Customer score query API"
  protocol_type = "HTTP"

  dynamic "cors_configuration" {
    for_each = var.customer_web_hosting[*]

    content {
      allow_origins = [cors_configuration.value.origin]
      allow_methods = ["GET", "POST", "PATCH", "OPTIONS"]
      allow_headers = ["authorization", "content-type", "idempotency-key"]
    }
  }
}

resource "aws_apigatewayv2_authorizer" "customer_query" {
  api_id           = aws_apigatewayv2_api.customer_query.id
  name             = "${var.name_prefix}-customer-query-jwt"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.customer_web.id]
    issuer   = "https://${aws_cognito_user_pool.customers.endpoint}"
  }
}
