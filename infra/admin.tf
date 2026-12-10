# =============================================================================
# admin.tf — Backend do Painel de Operações (/admin/operacoes)
# =============================================================================
# Fluxo:
#
#   Painel (GitHub Pages, HTTPS)
#     │ 1. login / cadastro direto no Cognito  → recebe um token
#     │ 2. chama a API com "Authorization: Bearer <token>"
#     ▼
#   API Gateway (HTTP API) ── valida o token (JWT) ──► Lambda tcc-admin
#                                                        ├─ lê ASG, ALB, CloudWatch
#                                                        └─ SSM Run Command nas EC2 tcc-web
#
# Segurança (para o slide 11):
# - Ninguém chama a API sem token válido do Cognito (o API Gateway recusa antes).
# - A Lambda confere o GRUPO a cada chamada: pendente < operadores < admins.
# - Aprovar cadastros exige que o administrador tenha MFA ativo.
# - A Lambda só pode rodar comandos em instâncias com a tag Name=tcc-web, e só
#   o documento AWS-RunShellScript. O servidor web NÃO ganha permissão nenhuma.
# - Estresse sempre com tempo máximo (var.estresse_max_minutos).
# - Limite de 10 chamadas/s na API; logs de auditoria por 7 dias.
#
# Custo: Cognito (plano Essentials) grátis até 10.000 usuários ativos/mês;
# Lambda e API Gateway cobram por chamada (frações de centavo neste uso).
# =============================================================================

locals {
  # Endereço do painel no GitHub Pages (CORS só aceita esta origem)
  painel_url = "${var.origem_painel}/tcc-escola-tech/admin/operacoes/"
}

# ============================================================== COGNITO
resource "aws_cognito_user_pool" "painel" {
  name           = "tcc-painel-operacoes"
  user_pool_tier = "ESSENTIALS" # explícito: o plano PLUS não tem faixa gratuita

  # Login pelo e-mail; e-mail confirmado por código
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  username_configuration {
    case_sensitive = false
  }

  password_policy {
    minimum_length                   = 10
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = false
    temporary_password_validity_days = 7
  }

  # MFA opcional para todos; a Lambda EXIGE MFA do administrador para aprovar
  mfa_configuration = "OPTIONAL"
  software_token_mfa_configuration {
    enabled = true
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  # Qualquer pessoa com o link pode PEDIR acesso; só entra após aprovação
  admin_create_user_config {
    allow_admin_create_user_only = false

    invite_message_template {
      email_subject = "Escola Tech - acesso ao Painel de Operacoes"
      email_message = "Ola! Seu usuario do Painel de Operacoes: {username} . Senha temporaria: {####} . Acesse ${local.painel_url} e troque a senha no primeiro login."
      sms_message   = "Usuario {username} senha temporaria {####}"
    }
  }

  verification_message_template {
    default_email_option = "CONFIRM_WITH_CODE"
    email_subject        = "Escola Tech - codigo de confirmacao"
    email_message        = "Seu codigo de confirmacao do Painel de Operacoes: {####}"
  }

  deletion_protection = "INACTIVE" # permite o terraform destroy no dia 15

  tags = { Name = "tcc-painel-operacoes" }
}

# App client usado pelo painel (sem segredo: roda no navegador)
resource "aws_cognito_user_pool_client" "painel" {
  name         = "tcc-painel-web"
  user_pool_id = aws_cognito_user_pool.painel.id

  generate_secret               = false
  explicit_auth_flows           = ["ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  prevent_user_existence_errors = "ENABLED" # não revela se um e-mail existe
  enable_token_revocation       = true

  access_token_validity  = 60
  id_token_validity      = 60
  refresh_token_validity = 1
  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
}

resource "aws_cognito_user_group" "admins" {
  user_pool_id = aws_cognito_user_pool.painel.id
  name         = "admins"
  description  = "Administrador do painel: aprova cadastros e executa testes"
  precedence   = 1
}

resource "aws_cognito_user_group" "operadores" {
  user_pool_id = aws_cognito_user_pool.painel.id
  name         = "operadores"
  description  = "Usuarios aprovados: veem o estado e executam testes"
  precedence   = 2
}

# Administrador do painel: criado aqui, recebe senha temporária por e-mail
resource "aws_cognito_user" "admin" {
  user_pool_id = aws_cognito_user_pool.painel.id
  username     = var.email_alertas

  attributes = {
    email          = var.email_alertas
    email_verified = "true"
    name           = var.admin_nome
  }

  desired_delivery_mediums = ["EMAIL"]
}

resource "aws_cognito_user_in_group" "admin" {
  user_pool_id = aws_cognito_user_pool.painel.id
  group_name   = aws_cognito_user_group.admins.name
  username     = aws_cognito_user.admin.sub
}

# ============================================================== LAMBDA
data "archive_file" "admin" {
  type        = "zip"
  source_file = "${path.module}/lambda/admin/app.py"
  output_path = "${path.module}/.build/tcc-admin.zip"
}

resource "aws_cloudwatch_log_group" "admin" {
  name              = "/aws/lambda/tcc-admin"
  retention_in_days = 7
}

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "admin" {
  name               = "tcc-admin-lambda-role"
  description        = "Lambda do Painel de Operacoes: permissoes minimas"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_caller_identity" "atual" {}

data "aws_iam_policy_document" "admin" {
  # Logs de execução e auditoria
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.admin.arn}:*"]
  }

  # Leitura do estado (estas APIs não aceitam restrição por recurso)
  statement {
    sid = "LerEstado"
    actions = [
      "autoscaling:DescribeAutoScalingGroups",
      "autoscaling:DescribeScalingActivities",
      "elasticloadbalancing:DescribeTargetHealth",
      "cloudwatch:GetMetricData",
    ]
    resources = ["*"]
  }

  # Rodar comandos SÓ com o documento padrão de shell...
  statement {
    sid       = "SsmDocumento"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:aws:ssm:${var.regiao}::document/AWS-RunShellScript"]
  }

  # ...e SÓ nas instâncias do site (tag Name=tcc-web)
  statement {
    sid       = "SsmInstanciasDoSite"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:aws:ec2:${var.regiao}:${data.aws_caller_identity.atual.account_id}:instance/*"]
    condition {
      test     = "StringEquals"
      variable = "ssm:resourceTag/Name"
      values   = ["tcc-web"]
    }
  }

  # Gestão dos usuários do painel (só neste user pool)
  statement {
    sid = "CognitoPainel"
    actions = [
      "cognito-idp:ListUsers",
      "cognito-idp:AdminGetUser",
      "cognito-idp:AdminListGroupsForUser",
      "cognito-idp:AdminAddUserToGroup",
      "cognito-idp:AdminDeleteUser",
    ]
    resources = [aws_cognito_user_pool.painel.arn]
  }
}

resource "aws_iam_role_policy" "admin" {
  name   = "tcc-admin-permissoes"
  role   = aws_iam_role.admin.id
  policy = data.aws_iam_policy_document.admin.json
}

resource "aws_lambda_function" "admin" {
  function_name    = "tcc-admin"
  description      = "API do Painel de Operacoes (estado e testes de resiliencia)"
  role             = aws_iam_role.admin.arn
  runtime          = "python3.13"
  handler          = "app.handler"
  filename         = data.archive_file.admin.output_path
  source_code_hash = data.archive_file.admin.output_base64sha256
  timeout          = 20
  memory_size      = 256

  environment {
    variables = {
      ASG_NAME         = aws_autoscaling_group.web.name
      TG_ARN           = aws_lb_target_group.web.arn
      LB_SUFFIX        = aws_lb.web.arn_suffix
      USER_POOL_ID     = aws_cognito_user_pool.painel.id
      ESTRESSE_MAX_MIN = tostring(var.estresse_max_minutos)
      AZS              = "${aws_subnet.privada1.availability_zone},${aws_subnet.privada2.availability_zone}"
    }
  }

  depends_on = [aws_cloudwatch_log_group.admin, aws_iam_role_policy.admin]
}

# ============================================================== API GATEWAY
resource "aws_apigatewayv2_api" "admin" {
  name          = "tcc-admin-api"
  protocol_type = "HTTP"
  description   = "API do Painel de Operacoes"

  # Só o painel no GitHub Pages pode chamar a API pelo navegador
  cors_configuration {
    allow_origins = [var.origem_painel]
    allow_methods = ["GET", "POST", "OPTIONS"]
    allow_headers = ["authorization", "content-type"]
    max_age       = 300
  }
}

# Valida o token do Cognito antes de qualquer rota chegar na Lambda
resource "aws_apigatewayv2_authorizer" "cognito" {
  api_id           = aws_apigatewayv2_api.admin.id
  name             = "cognito"
  authorizer_type  = "JWT"
  identity_sources = ["$request.header.Authorization"]

  jwt_configuration {
    audience = [aws_cognito_user_pool_client.painel.id]
    issuer   = "https://cognito-idp.${var.regiao}.amazonaws.com/${aws_cognito_user_pool.painel.id}"
  }
}

resource "aws_apigatewayv2_integration" "admin" {
  api_id                 = aws_apigatewayv2_api.admin.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.admin.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "admin" {
  for_each = toset([
    "GET /eu",
    "GET /estado",
    "POST /acoes/estresse",
    "POST /acoes/derrubar-instancia",
    "POST /acoes/derrubar-az",
    "POST /acoes/restaurar",
    "GET /admin/cadastros",
    "POST /admin/aprovar",
    "POST /admin/recusar",
  ])

  api_id             = aws_apigatewayv2_api.admin.id
  route_key          = each.value
  target             = "integrations/${aws_apigatewayv2_integration.admin.id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.cognito.id
}

resource "aws_apigatewayv2_stage" "admin" {
  api_id      = aws_apigatewayv2_api.admin.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = 10
    throttling_burst_limit = 20
  }
}

resource "aws_lambda_permission" "api" {
  statement_id  = "PermitirApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.admin.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.admin.execution_arn}/*/*"
}
