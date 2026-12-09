# 서울 개발 환경에 콘솔로 등록한 리소스를 기존 이름으로 이어받습니다.
import {
  for_each = local.is_ubi_dev_seoul ? toset(["ubi_simulator"]) : toset([])
  to       = module.ingestion.aws_iot_topic_rule.simulator
  id       = each.value
}

import {
  for_each = local.is_ubi_dev_seoul ? toset(["ubi-simulator-publish"]) : toset([])
  to       = module.ingestion.aws_iot_policy.simulator
  id       = each.value
}

import {
  for_each = local.is_ubi_dev_seoul ? toset(["ubi-dev-preprocess/ubi_simulator"]) : toset([])
  to       = module.processing.aws_lambda_permission.simulator[0]
  id       = each.value
}

# 중단된 Apply에서 생성됐지만 상태에 기록되지 않은 조회 리소스를 이어받습니다.
import {
  for_each = local.is_ubi_dev_seoul ? toset(["ubi-dev-customer-score-query"]) : toset([])
  to       = module.query.aws_iam_role.customer_score_query
  id       = each.value
}

import {
  for_each = local.is_ubi_dev_seoul ? toset(["/aws/lambda/ubi-dev-customer-score-query"]) : toset([])
  to       = module.query.aws_cloudwatch_log_group.customer_score_query
  id       = each.value
}
