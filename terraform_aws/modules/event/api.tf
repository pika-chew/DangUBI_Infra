resource "aws_apigatewayv2_integration" "vehicle_registration" {
  count = length(local.deployed_event_functions) > 0 ? 1 : 0

  api_id                 = var.customer_api.id
  integration_type       = "AWS_PROXY"
  integration_method     = "POST"
  integration_uri        = aws_lambda_function.event["vehicle-registration"].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "vehicle_registration" {
  count = length(aws_apigatewayv2_integration.vehicle_registration)

  api_id               = var.customer_api.id
  route_key            = "POST /me/vehicles"
  target               = "integrations/${aws_apigatewayv2_integration.vehicle_registration[count.index].id}"
  authorization_type   = "JWT"
  authorizer_id        = var.customer_api.authorizer_id
  authorization_scopes = concat(tolist(one(aws_cognito_resource_server.customer_vehicles[*].scope_identifiers)), var.direct_login_scopes)

  depends_on = [aws_lambda_permission.event_vehicle_registration]
}

resource "aws_lambda_permission" "event_vehicle_registration" {
  count = length(local.deployed_event_functions) > 0 ? 1 : 0

  statement_id  = "AllowPostMeVehiclesInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.event["vehicle-registration"].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${var.customer_api.execution_arn}/${var.customer_api.stage_name}/POST/me/vehicles"
}

resource "aws_apigatewayv2_route" "vehicle_details" {
  count = length(aws_apigatewayv2_route.vehicle_registration)

  api_id               = var.customer_api.id
  route_key            = "PATCH /me/vehicles/{publicId}"
  target               = aws_apigatewayv2_route.vehicle_registration[count.index].target
  authorization_type   = aws_apigatewayv2_route.vehicle_registration[count.index].authorization_type
  authorizer_id        = aws_apigatewayv2_route.vehicle_registration[count.index].authorizer_id
  authorization_scopes = aws_apigatewayv2_route.vehicle_registration[count.index].authorization_scopes

  depends_on = [aws_lambda_permission.event_vehicle_details]
}

resource "aws_lambda_permission" "event_vehicle_details" {
  count = length(aws_apigatewayv2_integration.vehicle_registration)

  statement_id  = "AllowPatchMeVehicleInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.event["vehicle-registration"].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${var.customer_api.execution_arn}/${var.customer_api.stage_name}/PATCH/me/vehicles/*"
}
