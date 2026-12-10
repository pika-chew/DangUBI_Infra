resource "aws_apigatewayv2_stage" "customer_query" {
  count = length(aws_apigatewayv2_integration.customer_score_query)

  api_id      = aws_apigatewayv2_api.customer_query.id
  name        = local.customer_query_stage_name
  auto_deploy = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.customer_query_api.arn
    format = jsonencode({
      requestId            = "$context.requestId"
      requestTimeEpoch     = "$context.requestTimeEpoch"
      routeKey             = "$context.routeKey"
      status               = "$context.status"
      responseLength       = "$context.responseLength"
      responseLatencyMs    = "$context.responseLatency"
      integrationLatencyMs = "$context.integration.latency"
    })
  }

  # 라우트가 공개되기 전에 API Gateway에 Lambda 호출 권한을 부여합니다.
  depends_on = [aws_lambda_permission.customer_score_query]
}
