locals {
  customer_user_pool_name = "${var.name_prefix}-customers"
}

resource "aws_cognito_user_pool" "customers" {
  name                     = local.customer_user_pool_name
  user_pool_tier           = "LITE"
  deletion_protection      = "ACTIVE"
  mfa_configuration        = "OFF"
  auto_verified_attributes = ["email"]

  dynamic "lambda_config" {
    for_each = var.post_confirmation[*]

    content {
      post_confirmation = lambda_config.value.lambda_arn
    }
  }

  # 사용자가 웹에서 직접 가입할 수 있습니다.
  admin_create_user_config {
    allow_admin_create_user_only = false
  }

  # 로그인에는 가명 사용자명 (대소문자 구분 X), 점수 조회에는 토큰의 sub를 사용합니다.
  username_configuration {
    case_sensitive = false
  }

  schema {
    name                = "email"
    attribute_data_type = "String"
    mutable             = true
    required            = true

    string_attribute_constraints {
      min_length = 0
      max_length = 2048
    }
  }

  # 새 이메일을 검증할 때까지 기존 이메일로 계정을 복구할 수 있습니다.
  user_attribute_update_settings {
    attributes_require_verification_before_update = ["email"]
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  password_policy {
    minimum_length    = 6
    require_lowercase = false
    require_uppercase = false
    require_numbers   = false
    require_symbols   = false
  }
}
