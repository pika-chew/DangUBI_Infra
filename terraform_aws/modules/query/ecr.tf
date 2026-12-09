resource "aws_ecr_repository" "customer_score_query" {
  name                 = local.customer_score_query_name
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false

  encryption_configuration {
    encryption_type = "AES256"
  }

  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_repository_policy" "customer_score_query" {
  repository = aws_ecr_repository.customer_score_query.name

  # 이미지가 없어도 예정된 함수 이름으로 Lambda의 가져오기 권한을 설정합니다.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "LambdaImageRetrieval"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
      Condition = {
        ArnLike = {
          "aws:SourceArn" = "arn:aws:lambda:${aws_ecr_repository.customer_score_query.region}:${var.aws_account_id}:function:${local.customer_score_query_name}"
        }
      }
    }]
  })
}
