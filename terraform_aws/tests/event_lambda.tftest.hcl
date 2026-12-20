mock_provider "aws" {
  mock_resource "aws_ecr_repository" {
    defaults = {
      region         = "ap-northeast-2"
      repository_url = "821527508076.dkr.ecr.ap-northeast-2.amazonaws.com/ubi-dev-user-events"
    }
  }

  mock_resource "aws_sqs_queue" {
    defaults = {
      arn = "arn:aws:sqs:ap-northeast-2:821527508076:user-events.fifo"
      url = "https://sqs.ap-northeast-2.amazonaws.com/821527508076/user-events.fifo"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::821527508076:role/mock"
    }
  }

  mock_resource "aws_lambda_function" {
    defaults = {
      arn        = "arn:aws:lambda:ap-northeast-2:821527508076:function:mock"
      invoke_arn = "arn:aws:apigateway:ap-northeast-2:lambda:path/2015-03-31/functions/arn:aws:lambda:ap-northeast-2:821527508076:function:mock/invocations"
    }
  }

  mock_resource "aws_cognito_resource_server" {
    defaults = {
      scope_identifiers = ["customer-vehicles/register"]
    }
  }

  mock_resource "aws_cognito_user_pool" {
    defaults = {
      arn = "arn:aws:cognito-idp:ap-northeast-2:821527508076:userpool/ap-northeast-2_mock"
    }
  }

  mock_data "aws_cognito_user_pools" {
    defaults = {
      ids  = ["ap-northeast-2_mock"]
      arns = ["arn:aws:cognito-idp:ap-northeast-2:821527508076:userpool/ap-northeast-2_mock"]
    }
  }

}

variables {
  name_prefix               = "ubi-dev"
  aws_account_id            = "821527508076"
  enabled                   = true
  log_retention_days        = 7
  customer_user_pool_id     = "ap-northeast-2_mock"
  customer_user_pool_name   = "ubi-dev-customers"
  customer_score_table_name = "mock-scores"
  customer_score_table_arn  = "arn:aws:dynamodb:ap-northeast-2:821527508076:table/mock-scores"
  customer_api = {
    id            = "mockapi"
    execution_arn = "arn:aws:execute-api:ap-northeast-2:821527508076:mockapi"
    authorizer_id = "mock-authorizer"
    stage_name    = "$default"
  }
}

run "bootstrap_event_ecr" {
  command = apply

  module {
    source = "./modules/event"
  }

  assert {
    condition = (
      one(aws_ecr_repository.event[*].name) == "ubi-dev-user-events" &&
      one(aws_sqs_queue.user_events[*].name) == "user-events.fifo" &&
      length(aws_lambda_function.event) == 0 &&
      output.post_confirmation == null &&
      length(aws_apigatewayv2_route.vehicle_registration) == 0 &&
      length(aws_apigatewayv2_route.vehicle_details) == 0 &&
      length(aws_lambda_permission.event_vehicle_details) == 0 &&
      length(aws_iam_role.vehicle_registration) == 0 &&
      length(output.vehicle_registration_scopes) == 0
    )
    error_message = "ECR bootstrap must leave the FIFO queue available without creating Lambda functions or enabling integrations."
  }
  # 처리하지 못한 사용자 이벤트는 5번 받은 뒤 FIFO DLQ로 옮긴다(DangUBI_Sync 메시지 계약).
  assert {
    condition = (
      one(aws_sqs_queue.user_events_dlq[*].name) == "user-events-dlq.fifo" &&
      one(aws_sqs_queue.user_events_dlq[*].fifo_queue) &&
      jsondecode(one(aws_sqs_queue.user_events[*].redrive_policy)).maxReceiveCount == 5 &&
      jsondecode(one(aws_sqs_queue.user_events[*].redrive_policy)).deadLetterTargetArn == one(aws_sqs_queue.user_events_dlq[*].arn)
    )
    error_message = "user-events.fifo must redrive to the FIFO DLQ after 5 receives."
  }
}

run "connect_event_lambdas" {
  command = apply

  module {
    source = "./modules/event"
  }

  variables {
    image_uri           = "821527508076.dkr.ecr.ap-northeast-2.amazonaws.com/ubi-dev-user-events@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    direct_login_scopes = ["aws.cognito.signin.user.admin"]
  }

  override_resource {
    target = aws_iam_role.vehicle_registration[0]
    values = {
      arn = "arn:aws:iam::821527508076:role/mock-registration"
    }
  }

  assert {
    condition = (
      aws_lambda_function.event["vehicle-registration"].role == aws_iam_role.vehicle_registration[0].arn &&
      aws_lambda_function.event["post-confirmation"].role == aws_iam_role.event[0].arn &&
      aws_lambda_function.event["vehicle-registration"].environment[0].variables.CUSTOMER_SCORE_TABLE_NAME == var.customer_score_table_name &&
      !contains(keys(aws_lambda_function.event["post-confirmation"].environment[0].variables), "CUSTOMER_SCORE_TABLE_NAME") &&
      aws_iam_role_policy.vehicle_registration[0].role == aws_iam_role.vehicle_registration[0].id &&
      length(jsondecode(aws_iam_role_policy.vehicle_registration[0].policy).Statement) == 3 &&
      alltrue([for st in jsondecode(aws_iam_role_policy.vehicle_registration[0].policy).Statement : st.Effect == "Allow"]) &&
      jsondecode(aws_iam_role_policy.vehicle_registration[0].policy).Statement[0].Action == "sqs:SendMessage" &&
      jsondecode(aws_iam_role_policy.vehicle_registration[0].policy).Statement[0].Resource == one(aws_sqs_queue.user_events[*].arn) &&
      toset(jsondecode(aws_iam_role_policy.vehicle_registration[0].policy).Statement[1].Action) == toset(["logs:CreateLogStream", "logs:PutLogEvents"]) &&
      jsondecode(aws_iam_role_policy.vehicle_registration[0].policy).Statement[1].Resource == "${aws_cloudwatch_log_group.event["vehicle-registration"].arn}:log-stream:*" &&
      jsondecode(aws_iam_role_policy.vehicle_registration[0].policy).Statement[2].Action == "dynamodb:UpdateItem" &&
      jsondecode(aws_iam_role_policy.vehicle_registration[0].policy).Statement[2].Resource == var.customer_score_table_arn
    )
    error_message = "Only registration may update the Query table, retaining FIFO send and its own log stream access."
  }

  assert {
    condition = (
      aws_apigatewayv2_route.vehicle_details[0].route_key == "PATCH /me/vehicles/{publicId}" &&
      aws_apigatewayv2_route.vehicle_details[0].target == aws_apigatewayv2_route.vehicle_registration[0].target &&
      aws_apigatewayv2_route.vehicle_details[0].authorization_type == "JWT" &&
      aws_apigatewayv2_route.vehicle_details[0].authorizer_id == var.customer_api.authorizer_id &&
      aws_apigatewayv2_route.vehicle_details[0].authorization_scopes == aws_apigatewayv2_route.vehicle_registration[0].authorization_scopes &&
      aws_lambda_permission.event_vehicle_details[0].function_name == aws_lambda_function.event["vehicle-registration"].function_name &&
      aws_lambda_permission.event_vehicle_details[0].source_arn == "${var.customer_api.execution_arn}/${var.customer_api.stage_name}/PATCH/me/vehicles/*"
    )
    error_message = "PATCH must reuse the POST integration and JWT policy with a path-specific invoke permission."
  }

  assert {
    condition = (
      length(aws_lambda_function.event) == 2 &&
      alltrue([
        for entry, fn in aws_lambda_function.event :
        fn.image_uri == var.image_uri &&
        one(fn.architectures) == "arm64" &&
        one(fn.image_config[0].entry_point) == "/var/task/${entry}" &&
        fn.environment[0].variables.USER_EVENTS_QUEUE_URL == one(aws_sqs_queue.user_events[*].url)
      ])
    )
    error_message = "Both ARM64 entry points must use the Event ECR digest and the configured queue."
  }

  assert {
    condition = (
      output.post_confirmation.lambda_arn == aws_lambda_function.event["post-confirmation"].arn &&
      one(aws_lambda_permission.event_post_confirmation[*].source_arn) == one(data.aws_cognito_user_pools.customer[0].arns) &&
      one(aws_lambda_permission.event_post_confirmation[*].function_name) == aws_lambda_function.event["post-confirmation"].function_name
    )
    error_message = "Only the customer pool must invoke the signup function through Cognito."
  }

  assert {
    condition = (
      aws_apigatewayv2_route.vehicle_registration[0].route_key == "POST /me/vehicles" &&
      aws_apigatewayv2_route.vehicle_registration[0].authorization_type == "JWT" &&
      aws_apigatewayv2_route.vehicle_registration[0].authorizer_id == var.customer_api.authorizer_id &&
      toset(aws_apigatewayv2_route.vehicle_registration[0].authorization_scopes) == toset(["customer-vehicles/register", "aws.cognito.signin.user.admin"]) &&
      one(output.vehicle_registration_scopes) == "customer-vehicles/register" &&
      aws_apigatewayv2_integration.vehicle_registration[0].payload_format_version == "2.0" &&
      aws_apigatewayv2_integration.vehicle_registration[0].integration_uri == aws_lambda_function.event["vehicle-registration"].invoke_arn &&
      one(aws_lambda_permission.event_vehicle_registration[*].source_arn) == "${var.customer_api.execution_arn}/${var.customer_api.stage_name}/POST/me/vehicles"
    )
    error_message = "Vehicle registration must accept the write scope or the direct sign-in scope through the customer JWT authorizer and use the payload 2.0 integration."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.event[0].policy).Statement[0].Action == "sqs:SendMessage" &&
      jsondecode(aws_iam_role_policy.event[0].policy).Statement[0].Resource == one(aws_sqs_queue.user_events[*].arn) &&
      length(jsondecode(aws_iam_role_policy.event[0].policy).Statement) == 2 &&
      toset(jsondecode(aws_iam_role_policy.event[0].policy).Statement[1].Action) == toset(["logs:CreateLogStream", "logs:PutLogEvents"])
    )
    error_message = "The execution role must have only queue send and function logging permissions."
  }
}

run "connect_customer_pool_and_client" {
  command = apply

  module {
    source = "./modules/query"
  }

  variables {
    customer_web_hosting = { origin = "https://example.com" }
    customer_web_urls = {
      callback_url = "https://example.com/callback"
      logout_url   = "https://example.com/logout"
    }
    post_confirmation           = run.connect_event_lambdas.post_confirmation
    vehicle_registration_scopes = run.connect_event_lambdas.vehicle_registration_scopes
    direct_login_scopes         = ["aws.cognito.signin.user.admin"]
    image_uri                   = "821527508076.dkr.ecr.ap-northeast-2.amazonaws.com/ubi-dev-customer-score-query@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }

  assert {
    condition = (
      toset(one(aws_apigatewayv2_api.customer_query.cors_configuration).allow_methods) == toset(["GET", "POST", "PATCH", "OPTIONS"]) &&
      toset(one(aws_apigatewayv2_api.customer_query.cors_configuration).allow_origins) == toset([var.customer_web_hosting.origin])
    )
    error_message = "PATCH must preserve existing methods and the configured web origin."
  }

  override_resource {
    target = aws_cognito_resource_server.customer_scores
    values = {
      scope_identifiers = ["customer-scores/read"]
    }
  }

  override_resource {
    target = aws_apigatewayv2_api.customer_query
    values = {
      execution_arn = "arn:aws:execute-api:ap-northeast-2:821527508076:mockapi"
    }
  }

  override_resource {
    target = aws_cloudwatch_log_group.customer_query_api
    values = {
      arn = "arn:aws:logs:ap-northeast-2:821527508076:log-group:/aws/apigateway/ubi-dev-customer-query"
    }
  }

  assert {
    condition = (
      one(aws_cognito_user_pool.customers.lambda_config).post_confirmation == run.connect_event_lambdas.post_confirmation.lambda_arn &&
      toset(aws_cognito_user_pool_client.customer_web.allowed_oauth_scopes) == toset(["openid", "customer-scores/read", "customer-vehicles/register"])
    )
    error_message = "The existing customer pool and web client must use the Event trigger and registration scope."
  }

  assert {
    condition = sort([for route in aws_apigatewayv2_route.customer_score_query : route.route_key]) == tolist([
      "GET /me/vehicles",
      "GET /me/vehicles/{publicId}/events",
      "GET /me/vehicles/{publicId}/score",
      "GET /me/vehicles/{publicId}/score-reports",
    ])
    error_message = "The customer query API must expose exactly the vehicle list, latest score, score history, and event list routes."
  }

  assert {
    condition = alltrue([
      for route in aws_apigatewayv2_route.customer_score_query :
      route.authorization_type == "JWT" &&
      route.authorizer_id == aws_apigatewayv2_authorizer.customer_query.id &&
      toset(route.authorization_scopes) == toset(["customer-scores/read", "aws.cognito.signin.user.admin"])
    ])
    error_message = "All customer query routes must accept the read scope or the direct sign-in scope through the customer JWT authorizer."
  }
}
