output "customer_score_table_name" {
  description = "고객 점수 조회용 DynamoDB 테이블 이름"
  value       = aws_dynamodb_table.customer_scores_v2.name
}

output "customer_score_table_arn" {
  description = "고객 점수 조회용 DynamoDB 테이블 ARN"
  value       = aws_dynamodb_table.customer_scores_v2.arn
}

output "customer_user_pool_id" {
  description = "고객 로그인용 Cognito 사용자 풀 ID"
  value       = aws_cognito_user_pool.customers.id
}

output "customer_score_read_scope" {
  description = "고객 점수 조회에 필요한 Cognito OAuth 스코프"
  value       = one(aws_cognito_resource_server.customer_scores.scope_identifiers)
}

output "customer_app_client_id" {
  description = "고객 웹 로그인용 Cognito 앱 클라이언트 ID"
  value       = aws_cognito_user_pool_client.customer_web.id
}

output "customer_auth_url" {
  description = "고객 웹 로그인에 사용하는 Cognito OAuth 기본 URL"
  value       = "https://${aws_cognito_user_pool_domain.customer_web.domain}.auth.${aws_cognito_user_pool_domain.customer_web.region}.amazoncognito.com"
}

output "customer_query_api_url" {
  description = "고객 점수 조회용 HTTP API 기본 URL"
  value       = aws_apigatewayv2_api.customer_query.api_endpoint
}

output "customer_query_api_id" {
  description = "CloudWatch 지표 조회에 사용할 고객 점수 HTTP API ID"
  value       = aws_apigatewayv2_api.customer_query.id
}

output "customer_score_query_function_name" {
  description = "CloudWatch 지표 조회에 사용할 고객 점수 조회 Lambda 이름"
  value       = local.customer_score_query_name
}

output "customer_score_query_repository_url" {
  description = "고객 점수 조회 Lambda 이미지 업로드용 ECR 주소"
  value       = aws_ecr_repository.customer_score_query.repository_url
}

output "customer_user_pool_arn" {
  description = "Event Lambda 호출 권한을 제한할 고객 User Pool ARN"
  value       = aws_cognito_user_pool.customers.arn
}

output "customer_query_api_execution_arn" {
  description = "Event Lambda 호출 권한을 제한할 고객 HTTP API 실행 ARN"
  value       = aws_apigatewayv2_api.customer_query.execution_arn
}

output "customer_query_authorizer_id" {
  description = "차량 등록 라우트에서 재사용할 Cognito JWT 인증 설정 ID"
  value       = aws_apigatewayv2_authorizer.customer_query.id
}

output "customer_query_stage_name" {
  description = "차량 등록 라우트가 사용하는 HTTP API 스테이지 이름"
  value       = local.customer_query_stage_name
}
