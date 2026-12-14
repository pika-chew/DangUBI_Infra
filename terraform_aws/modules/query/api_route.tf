locals {
  customer_query_routes = {
    ListVehicles          = "GET /me/vehicles"
    GetVehicleScore       = "GET /me/vehicles/{publicId}/score"
    ListScoreReports      = "GET /me/vehicles/{publicId}/score-reports"
    ListVehicleEvents     = "GET /me/vehicles/{publicId}/events"
    GetVehicleEvent       = "GET /me/vehicles/{publicId}/events/{eventId}"
    GetVehicleLinkRequest = "GET /me/vehicle-link-requests/{requestId}"
  }
}

resource "aws_apigatewayv2_route" "customer_score_query" {
  for_each = var.image_uri == null ? {} : local.customer_query_routes

  api_id               = aws_apigatewayv2_api.customer_query.id
  route_key            = each.value
  target               = "integrations/${one(aws_apigatewayv2_integration.customer_score_query[*].id)}"
  authorization_type   = "JWT"
  authorizer_id        = aws_apigatewayv2_authorizer.customer_query.id
  authorization_scopes = concat(tolist(aws_cognito_resource_server.customer_scores.scope_identifiers), var.direct_login_scopes)
}
