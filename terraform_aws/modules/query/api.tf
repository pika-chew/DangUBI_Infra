resource "aws_apigatewayv2_api" "customer_query" {
  name          = "${var.name_prefix}-customer-query"
  description   = "Customer score query API"
  protocol_type = "HTTP"
}
