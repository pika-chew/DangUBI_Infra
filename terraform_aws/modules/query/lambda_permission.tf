locals {
  customer_query_stage_name = "$default"
}

resource "aws_lambda_permission" "customer_score_query" {
  count = length(aws_apigatewayv2_route.customer_score_query)

  statement_id  = "AllowCustomerScoreRouteInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.customer_score_query[count.index].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn = format(
    "%s/%s/%s",
    aws_apigatewayv2_api.customer_query.execution_arn,
    local.customer_query_stage_name,
    replace(aws_apigatewayv2_route.customer_score_query[count.index].route_key, " ", ""),
  )
}
