# =============================================================================
# outputs.tf — Informações mostradas no fim do "terraform apply"
# =============================================================================

output "url_do_site" {
  description = "Endereco publico do site (pelo ALB)"
  value       = "http://${aws_lb.web.dns_name}"
}

output "url_do_health" {
  description = "Endpoint consultado pelo ALB"
  value       = "http://${aws_lb.web.dns_name}/health"
}

output "auto_scaling_group" {
  description = "Nome do ASG (usado nos testes de carga e falha)"
  value       = aws_autoscaling_group.web.name
}

output "target_group_arn" {
  description = "ARN do target group (para consultar a saude das instancias)"
  value       = aws_lb_target_group.web.arn
}

output "dashboard_url" {
  description = "Dashboard do CloudWatch (Fase 4)"
  value       = "https://${var.regiao}.console.aws.amazon.com/cloudwatch/home?region=${var.regiao}#dashboards/dashboard/${aws_cloudwatch_dashboard.principal.dashboard_name}"
}

output "topico_alertas" {
  description = "Topico SNS dos alarmes (confirme a inscricao no e-mail)"
  value       = aws_sns_topic.alertas.arn
}

output "ami_em_uso" {
  description = "AMI fixa usada pelas EC2"
  value       = var.ami_id
}

output "ami_mais_recente_disponivel" {
  description = "AMI mais nova do Amazon Linux 2023. Se for diferente da em uso, atualizar e uma decisao do grupo"
  value       = data.aws_ami.al2023.id
}

# ---------------------------------------------------------------- Painel de Operacoes
output "painel_url" {
  description = "Endereco do Painel de Operacoes (GitHub Pages)"
  value       = local.painel_url
}

output "painel_api_url" {
  description = "Endereco da API do painel"
  value       = aws_apigatewayv2_api.admin.api_endpoint
}

# Conteudo do arquivo admin/operacoes/config.js (nenhum valor aqui e secreto)
output "painel_config_js" {
  description = "Copie para admin/operacoes/config.js no repositorio"
  value       = <<-EOT
    // Gerado por: terraform output -raw painel_config_js
    window.TCC_CONFIG = {
      regiao: "${var.regiao}",
      apiUrl: "${aws_apigatewayv2_api.admin.api_endpoint}",
      clientId: "${aws_cognito_user_pool_client.painel.id}",
      siteUrl: "http://${aws_lb.web.dns_name}",
      dashboardUrl: "https://${var.regiao}.console.aws.amazon.com/cloudwatch/home?region=${var.regiao}#dashboards/dashboard/${aws_cloudwatch_dashboard.principal.dashboard_name}"
    };
  EOT
}
