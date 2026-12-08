locals {
  firehose_policy_bucket_arns = {
    for name, destination in local.firehose_destinations :
    name => distinct(compact([
      aws_s3_bucket.processed.arn,
      destination.bucket_arn,
      name == "service" ? var.service_firehose_iam_bucket_arn : null,
    ]))
  }
}

resource "aws_iam_role" "firehose" {
  for_each = local.firehose_destinations

  name = "${each.value.stream_name}-delivery"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "firehose.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "firehose" {
  for_each = local.firehose_destinations

  name = "${each.value.stream_name}-delivery"
  role = aws_iam_role.firehose[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "InspectDestinationBucket"
        Effect   = "Allow"
        Action   = ["s3:GetBucketLocation", "s3:ListBucket", "s3:ListBucketMultipartUploads"]
        Resource = local.firehose_policy_bucket_arns[each.key]
      },
      {
        Sid    = "DeliverProcessedRecords"
        Effect = "Allow"
        Action = [
          "s3:GetObject", "s3:PutObject", "s3:AbortMultipartUpload", "s3:ListMultipartUploadParts"
        ]
        Resource = flatten([
          for bucket_arn in local.firehose_policy_bucket_arns[each.key] : [
            "${bucket_arn}/${each.value.data_prefix}*",
            "${bucket_arn}/${each.value.errors_prefix}*"
          ]
        ])
      },
      {
        Sid      = "WriteDeliveryLogs"
        Effect   = "Allow"
        Action   = ["logs:PutLogEvents"]
        Resource = aws_cloudwatch_log_stream.firehose[each.key].arn
      }
    ]
  })
}

resource "time_sleep" "firehose_iam_propagation" {
  for_each = local.firehose_destinations

  create_duration = "30s"

  triggers = {
    role_arn          = aws_iam_role.firehose[each.key].arn
    trust_policy_hash = sha256(aws_iam_role.firehose[each.key].assume_role_policy)
  }

  lifecycle {
    # 기존 state의 정책 해시는 무시하고 Terraform의 정책 변경에 맞춰 대기합니다.
    ignore_changes       = [triggers["role_policy_hash"]]
    replace_triggered_by = [aws_iam_role_policy.firehose[each.key]]
  }
}
