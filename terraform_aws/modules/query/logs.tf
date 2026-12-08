resource "aws_cloudwatch_log_group" "customer_score_query" {
  name              = "/aws/lambda/${local.customer_score_query_name}"
  retention_in_days = var.log_retention_days
}

resource "aws_cloudwatch_log_group" "customer_query_api" {
  name              = "/aws/apigateway/${aws_apigatewayv2_api.customer_query.name}"
  retention_in_days = var.log_retention_days
}
