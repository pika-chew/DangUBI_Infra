resource "aws_lambda_permission" "event_post_confirmation" {
  count = length(local.deployed_event_functions) > 0 ? 1 : 0

  statement_id   = "AllowCustomerPoolPostConfirmation"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.event["post-confirmation"].function_name
  principal      = "cognito-idp.amazonaws.com"
  source_arn     = var.customer_user_pool.arn
  source_account = var.aws_account_id
}

resource "aws_cognito_resource_server" "customer_vehicles" {
  count = length(local.deployed_event_functions) > 0 ? 1 : 0

  identifier   = "customer-vehicles"
  name         = "Customer Vehicle API"
  user_pool_id = var.customer_user_pool.id

  scope {
    scope_name        = "register"
    scope_description = "로그인한 고객의 본인 차량 등록 요청"
  }
}
