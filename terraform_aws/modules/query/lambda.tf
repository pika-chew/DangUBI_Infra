resource "aws_lambda_function" "customer_score_query" {
  # DangUBI_Query의 이미지가 ECR에 올라간 환경에서 함수를 생성합니다.
  count = var.image_uri == null ? 0 : 1

  function_name = local.customer_score_query_name
  description   = "Read the authenticated customer's vehicles, scores, and events"
  role          = aws_iam_role.customer_score_query.arn
  package_type  = "Image"
  image_uri     = var.image_uri
  architectures = ["arm64"]
  memory_size   = 128
  timeout       = 10

  environment {
    variables = {
      CUSTOMER_SCORE_TABLE_NAME = aws_dynamodb_table.customer_scores_v2.name
    }
  }

  depends_on = [aws_iam_role_policy.customer_score_query]
}
