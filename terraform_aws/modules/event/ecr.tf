resource "aws_ecr_repository" "event" {
  count = var.enabled ? 1 : 0

  name                 = "${var.name_prefix}-user-events"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false

  encryption_configuration {
    encryption_type = "AES256"
  }
  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_repository_policy" "event" {
  count      = length(aws_ecr_repository.event)
  repository = aws_ecr_repository.event[count.index].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "LambdaImageRetrieval"
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
      Condition = {
        ArnLike = {
          "aws:SourceArn" = [
            for name in values(local.event_function_names) :
            "arn:aws:lambda:${aws_ecr_repository.event[count.index].region}:${var.aws_account_id}:function:${name}"
          ]
        }
      }
    }]
  })
}
