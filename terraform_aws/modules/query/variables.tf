variable "name_prefix" {
  description = "루트에서 전달하는 프로젝트·환경 이름 접두사"
  type        = string
}

variable "aws_account_id" {
  description = "Cognito 도메인 접두사와 CloudWatch 로그 ARN에 사용할 AWS 계정 ID"
  type        = string
}

variable "aws_region" {
  description = "조회 Lambda의 CloudWatch 로그 ARN에 사용할 AWS 리전"
  type        = string
}

variable "customer_web_urls" {
  description = "고객 웹의 로그인 콜백 및 로그아웃 후 복귀 URL"
  type = object({
    callback_url = string
    logout_url   = string
  })
}
