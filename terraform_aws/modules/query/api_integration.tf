resource "aws_apigatewayv2_integration" "customer_score_query" {
  count = length(aws_lambda_function.customer_score_query)

  api_id                 = aws_apigatewayv2_api.customer_query.id
  integration_type       = "AWS_PROXY"
  integration_method     = "POST"
  integration_uri        = aws_lambda_function.customer_score_query[count.index].invoke_arn
  payload_format_version = "2.0"
}
