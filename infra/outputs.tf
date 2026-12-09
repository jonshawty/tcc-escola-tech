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
