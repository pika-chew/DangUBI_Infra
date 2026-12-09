resource "aws_apigatewayv2_route" "customer_score_query" {
  count = length(aws_apigatewayv2_integration.customer_score_query)

  api_id               = aws_apigatewayv2_api.customer_query.id
  route_key            = "GET /me/score"
  target               = "integrations/${aws_apigatewayv2_integration.customer_score_query[count.index].id}"
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.customer_query.id
  authorization_scopes = [one(aws_cognito_resource_server.customer_scores.scope_identifiers)]
}
