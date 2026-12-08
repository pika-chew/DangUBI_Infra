data "aws_partition" "current" {}

locals {
  customer_score_query_name     = "${var.name_prefix}-customer-score-query"
  customer_score_log_group_name = "/aws/lambda/${local.customer_score_query_name}"
}

resource "aws_iam_role" "customer_score_query" {
  name = local.customer_score_query_name

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "customer_score_query" {
  name = local.customer_score_query_name
  role = aws_iam_role.customer_score_query.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadCustomerScore"
        Effect   = "Allow"
        Action   = "dynamodb:GetItem"
        Resource = aws_dynamodb_table.customer_scores.arn
      },
      {
        Sid      = "WriteQueryLambdaLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "arn:${data.aws_partition.current.partition}:logs:${var.aws_region}:${var.aws_account_id}:log-group:${local.customer_score_log_group_name}:log-stream:*"
      }
    ]
  })
}
