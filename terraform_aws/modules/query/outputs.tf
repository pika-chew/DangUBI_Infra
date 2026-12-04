output "customer_score_table_name" {
  description = "고객 점수 조회용 DynamoDB 테이블 이름"
  value       = aws_dynamodb_table.customer_scores.name
}

output "customer_score_table_arn" {
  description = "고객 점수 조회용 DynamoDB 테이블 ARN"
  value       = aws_dynamodb_table.customer_scores.arn
}
