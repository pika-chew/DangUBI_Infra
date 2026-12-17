locals {
  customer_web_hosting_branch = "main"
  customer_web_hosting = local.is_ubi_dev_seoul ? {
    origin = "https://${local.customer_web_hosting_branch}.${aws_amplify_app.customer_web[0].default_domain}"
  } : null
}

resource "aws_amplify_app" "customer_web" {
  count = local.is_ubi_dev_seoul ? 1 : 0

  name         = "${local.name_prefix}-customer-web"
  repository   = "https://github.com/pika-chew/DangUBI_FE"
  access_token = var.amplify_github_access_token
  platform     = "WEB"

  build_spec = <<-YAML
    version: 1
    frontend:
      phases:
        preBuild:
          commands:
            - nvm use 22
            - npm exec --yes --package=pnpm@9.13.2 -- pnpm install --frozen-lockfile
        build:
          commands:
            - npm exec --yes --package=pnpm@9.13.2 -- pnpm run build
      artifacts:
        baseDirectory: dist
        files:
          - '**/*'
  YAML

  # 로그인 콜백처럼 파일 확장자가 없는 React 라우트만 index.html로 보냅니다.
  custom_rule {
    source = "</^[^.]+$/>"
    target = "/index.html"
    status = "200"
  }

  lifecycle {
    # 최초 생성에만 GitHub 토큰을 보내고 이후 빈 값으로 갱신하지 않습니다.
    ignore_changes = [access_token]
  }
}

resource "aws_amplify_branch" "customer_web" {
  count = length(aws_amplify_app.customer_web)

  app_id            = aws_amplify_app.customer_web[count.index].id
  branch_name       = local.customer_web_hosting_branch
  enable_auto_build = true

  # 앱이 먼저 기본 도메인을 생성한 뒤 Cognito·API 설정을 브랜치에 전달합니다.
  environment_variables = {
    VITE_COGNITO_REGION       = var.aws_region
    VITE_COGNITO_USER_POOL_ID = module.query.customer_user_pool_id
    VITE_COGNITO_CLIENT_ID    = module.query.customer_app_client_id
    VITE_COGNITO_DOMAIN       = module.query.customer_auth_url
    VITE_COGNITO_SCOPES       = join(" ", concat(["openid", module.query.customer_score_read_scope], module.event.vehicle_registration_scopes))
    VITE_CUSTOMER_API_URL     = module.query.customer_query_api_url
  }
}
