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
