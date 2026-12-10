data "aws_cognito_user_pools" "customer" {
  count = length(local.deployed_event_functions) > 0 ? 1 : 0

  name = var.customer_user_pool_name

  lifecycle {
    postcondition {
      condition     = length(self.arns) == 1
      error_message = "가입 확인을 연결할 기존 Cognito User Pool은 같은 이름으로 정확히 하나 존재해야 합니다."
    }
  }
}

resource "aws_lambda_permission" "event_post_confirmation" {
  count = length(data.aws_cognito_user_pools.customer)

  statement_id   = "AllowCustomerPoolPostConfirmation"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.event["post-confirmation"].function_name
  principal      = "cognito-idp.amazonaws.com"
  source_arn     = one(data.aws_cognito_user_pools.customer[count.index].arns)
  source_account = var.aws_account_id
}

resource "aws_cognito_resource_server" "customer_vehicles" {
  count = length(local.deployed_event_functions) > 0 ? 1 : 0

  identifier   = "customer-vehicles"
  name         = "Customer Vehicle API"
  user_pool_id = var.customer_user_pool_id

  scope {
    scope_name        = "register"
    scope_description = "로그인한 고객의 본인 차량 등록 요청"
  }
}
