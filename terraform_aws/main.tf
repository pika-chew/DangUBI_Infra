locals {
  name_prefix = "${var.project_name}-${var.environment}"

  is_ubi_dev_seoul = local.name_prefix == "ubi-dev" && var.aws_account_id == "821527508076" && var.aws_region == "ap-northeast-2"

  # 직접 로그인으로 발급한 Cognito 액세스 토큰에는 사용자 풀의 기본 스코프가 들어갑니다.
  customer_direct_login_scopes = local.is_ubi_dev_seoul ? ["aws.cognito.signin.user.admin"] : []

  service_firehose_destination = local.is_ubi_dev_seoul ? {
    time_zone = "Asia/Seoul"
  } : null
}

module "ingestion" {
  source = "./modules/ingestion"

  name_prefix        = local.name_prefix
  aws_region         = var.aws_region
  aws_account_id     = var.aws_account_id
  device_csrs        = { for id, csr_path in var.iot_device_csr_paths : id => file(csr_path) }
  topic_prefix       = "${var.project_name}/${var.environment}/vehicles"
  log_retention_days = var.cloudwatch_log_retention_days
  rule_enabled       = var.iot_rule_enabled

  lambda_function_arn = module.processing.function_arn
}

module "archive" {
  source = "./modules/archive"

  name_prefix    = local.name_prefix
  aws_account_id = var.aws_account_id
  aws_region     = var.aws_region

  providers = {
    aws = aws
  }
}

module "delivery" {
  source = "./modules/delivery"

  name_prefix                         = local.name_prefix
  aws_region                          = var.aws_region
  aws_account_id                      = var.aws_account_id
  log_retention_days                  = var.cloudwatch_log_retention_days
  visibility_timeout_seconds          = var.sqs_visibility_timeout_seconds
  firehose_buffering_size_mib         = var.firehose_buffering_size_mib
  firehose_buffering_interval_seconds = var.firehose_buffering_interval_seconds
  service_firehose_destination        = local.service_firehose_destination
  service_firehose_iam_bucket_arn     = local.is_ubi_dev_seoul ? "arn:aws:s3:::test-bucket-821527508076-ap-northeast-2-an" : null
  s3_queue_notifications_enabled      = var.s3_queue_notifications_enabled
}

module "processing" {
  source = "./modules/processing"

  image_uri             = var.processing_image_uri
  name_prefix           = local.name_prefix
  failure_bucket_arn    = module.archive.bucket_arn
  aws_region            = var.aws_region
  aws_account_id        = var.aws_account_id
  log_retention_days    = var.cloudwatch_log_retention_days
  iot_rule_arn          = module.ingestion.iot_rule_arn
  delivery_destinations = module.delivery.lambda_destinations
}

module "query" {
  source = "./modules/query"

  name_prefix                 = local.name_prefix
  aws_account_id              = var.aws_account_id
  customer_web_urls           = var.customer_web_urls
  customer_web_hosting        = local.customer_web_hosting
  log_retention_days          = var.cloudwatch_log_retention_days
  image_uri                   = var.customer_score_query_image_uri
  post_confirmation           = module.event.post_confirmation
  vehicle_registration_scopes = module.event.vehicle_registration_scopes
  direct_login_scopes         = local.customer_direct_login_scopes
}

module "event" {
  source = "./modules/event"

  enabled                   = local.is_ubi_dev_seoul
  name_prefix               = local.name_prefix
  aws_account_id            = var.aws_account_id
  log_retention_days        = var.cloudwatch_log_retention_days
  image_uri                 = var.event_image_uri
  customer_score_table_name = module.query.customer_score_table_name
  customer_score_table_arn  = module.query.customer_score_table_arn
  customer_user_pool_id     = module.query.customer_user_pool_id
  customer_user_pool_name   = module.query.customer_user_pool_name
  direct_login_scopes       = local.customer_direct_login_scopes
  customer_api = {
    id            = module.query.customer_query_api_id
    execution_arn = module.query.customer_query_api_execution_arn
    authorizer_id = module.query.customer_query_authorizer_id
    stage_name    = module.query.customer_query_stage_name
  }
}

moved {
  from = module.query.aws_sqs_queue.user_events
  to   = module.event.aws_sqs_queue.user_events
}

module "monitoring" {
  source = "./modules/monitoring"

  name_prefix                 = local.name_prefix
  aws_region                  = var.aws_region
  queue_name                  = module.delivery.queue_name
  dlq_name                    = module.delivery.dlq_name
  queue_age_threshold_seconds = var.sqs_age_alarm_threshold_seconds
  alarm_action_arns           = var.cloudwatch_alarm_action_arns
  log_retention_days          = var.cloudwatch_log_retention_days
  processing_function_name    = module.processing.function_name
  processing_log_group_name   = module.processing.function_log_group_name
  iot_rule_name               = module.ingestion.iot_rule_name
  iot_error_log_group_name    = module.ingestion.iot_error_log_group_name

  firehose_stream_name                 = module.delivery.firehose_stream_name
  firehose_log_group_name              = module.delivery.firehose_log_group_name
  firehose_freshness_threshold_seconds = max(300, var.firehose_buffering_interval_seconds * 2)

  # 사용자 이벤트 큐는 서울 개발 계정에만 있으므로 그때만 Sync 알람을 만든다.
  sync = module.event.user_events_queue_name == null ? null : {
    cloudwatch_namespace   = "DangUBI/Sync"
    user_events_queue_name = module.event.user_events_queue_name
    user_events_dlq_name   = module.event.user_events_dlq_name
  }

  customer_query_metrics = {
    user_pool_id  = module.query.customer_user_pool_id
    app_client_id = module.query.customer_app_client_id
    api_id        = module.query.customer_query_api_id
    function_name = module.query.customer_score_query_function_name
    table_name    = module.query.customer_score_table_name
  }
}
