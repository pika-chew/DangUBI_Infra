output "customer_score_table_name" {
  description = "고객 점수 조회용 DynamoDB 테이블 이름"
  value       = aws_dynamodb_table.customer_scores.name
}

output "customer_score_table_arn" {
  description = "고객 점수 조회용 DynamoDB 테이블 ARN"
  value       = aws_dynamodb_table.customer_scores.arn
}

output "customer_user_pool_id" {
  description = "고객 로그인용 Cognito 사용자 풀 ID"
  value       = aws_cognito_user_pool.customers.id
}
