locals {
  customer_score_query_name = "${var.name_prefix}-customer-score-query"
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
        Action   = ["dynamodb:GetItem", "dynamodb:Query"]
        Resource = aws_dynamodb_table.customer_scores_v2.arn
      },
      {
        Sid      = "WriteQueryLambdaLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.customer_score_query.arn}:log-stream:*"
      }
    ]
  })
}
