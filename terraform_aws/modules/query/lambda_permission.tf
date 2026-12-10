locals {
  customer_query_stage_name = "$default"
}

resource "aws_lambda_permission" "customer_score_query" {
  for_each = aws_apigatewayv2_route.customer_score_query

  statement_id  = "Allow${each.key}Invoke"
  action        = "lambda:InvokeFunction"
  function_name = one(aws_lambda_function.customer_score_query[*].function_name)
  principal     = "apigateway.amazonaws.com"

  # 호출 ARN에는 경로 파라미터 자리에 실제 값이 들어갑니다.
  source_arn = format(
    "%s/%s/%s",
    aws_apigatewayv2_api.customer_query.execution_arn,
    local.customer_query_stage_name,
    replace(replace(each.value.route_key, " ", ""), "/\\{[^}]+\\}/", "*"),
  )
}
