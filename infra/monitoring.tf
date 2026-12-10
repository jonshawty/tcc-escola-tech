# =============================================================================
# monitoring.tf — Fase 4: observabilidade (dashboard, alarmes e aviso por e-mail)
# =============================================================================
# Três peças:
#
# 1. TÓPICO SNS "tcc-alertas": o "megafone". Os alarmes publicam nele e ele
#    manda e-mail para quem está inscrito. A AWS envia um e-mail de confirmação:
#    só depois de clicar em "Confirm subscription" os alertas começam a chegar.
#
# 2. ALARMES (só NOTIFICAM, não mudam nada na infraestrutura):
#    - tcc-instancia-doente : alguma instância falhou no health check do ALB
#    - tcc-site-fora-do-ar  : nenhuma instância saudável (site caiu)
#    - tcc-erros-5xx        : o ALB devolveu erros 5xx aos alunos
#    - tcc-cpu-alta         : CPU acima de 80% por 5 minutos (aviso de pico)
#    Quem ESCALA o grupo continua sendo a política de CPU (asg.tf), que tem os
#    próprios alarmes criados pela AWS. Os daqui não interferem nela.
#
#    Por que não "menos de 2 saudáveis"? De madrugada o agendamento reduz o
#    grupo para 1 instância de propósito: esse alarme dispararia toda noite.
#
# 3. DASHBOARD "tcc-escola-tech": uma tela com CPU, quantidade de instâncias,
#    saúde, requisições, tempo de resposta e erros. É a tela da demonstração.
#
# Custo: dentro da camada gratuita do CloudWatch (até 10 alarmes e 3 dashboards).
# =============================================================================

locals {
  # Identificadores que o CloudWatch usa nas métricas do ALB e do target group
  alb_id = aws_lb.web.arn_suffix
  tg_id  = aws_lb_target_group.web.arn_suffix
  asg    = aws_autoscaling_group.web.name
}

# ---------------------------------------------------------------- SNS
resource "aws_sns_topic" "alertas" {
  name = "tcc-alertas"

  tags = { Name = "tcc-alertas" }
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alertas.arn
  protocol  = "email"
  endpoint  = var.email_alertas
}

# ---------------------------------------------------------------- Alarmes
# Alguma instância respondendo errado ao /health por 2 minutos seguidos.
resource "aws_cloudwatch_metric_alarm" "instancia_doente" {
  alarm_name          = "tcc-instancia-doente"
  alarm_description   = "Alguma EC2 falhou no health check do ALB (/health). O Auto Scaling deve substitui-la."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  dimensions          = { LoadBalancer = local.alb_id, TargetGroup = local.tg_id }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alertas.arn]
  ok_actions          = [aws_sns_topic.alertas.arn]
}

# Nenhuma instância saudável: o site está fora do ar.
resource "aws_cloudwatch_metric_alarm" "site_fora" {
  alarm_name          = "tcc-site-fora-do-ar"
  alarm_description   = "CRITICO: nenhuma instancia saudavel atras do ALB. O site esta fora do ar."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HealthyHostCount"
  dimensions          = { LoadBalancer = local.alb_id, TargetGroup = local.tg_id }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 1
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  treat_missing_data  = "breaching" # sem dados = considera fora do ar
  alarm_actions       = [aws_sns_topic.alertas.arn]
  ok_actions          = [aws_sns_topic.alertas.arn]
}

# 10 ou mais erros 5xx do ALB em 5 minutos (ex.: 502/503 quando um servidor cai).
resource "aws_cloudwatch_metric_alarm" "erros_5xx" {
  alarm_name          = "tcc-erros-5xx"
  alarm_description   = "O ALB devolveu 10 ou mais erros 5xx em 5 minutos."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_ELB_5XX_Count"
  dimensions          = { LoadBalancer = local.alb_id }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 10
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alertas.arn]
}

# Aviso de pico: CPU média acima de 80% por 5 minutos (só e-mail; quem escala
# é a política de CPU com alvo de 50%).
resource "aws_cloudwatch_metric_alarm" "cpu_alta" {
  alarm_name          = "tcc-cpu-alta"
  alarm_description   = "CPU media do grupo acima de 80% por 5 minutos (pico de acessos ou teste de carga)."
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { AutoScalingGroupName = local.asg }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 5
  comparison_operator = "GreaterThanThreshold"
  threshold           = 80
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alertas.arn]
  ok_actions          = [aws_sns_topic.alertas.arn]
}

# ---------------------------------------------------------------- Dashboard
resource "aws_cloudwatch_dashboard" "principal" {
  dashboard_name = "tcc-escola-tech"

  dashboard_body = jsonencode({
    widgets = [
      {
        type = "text", x = 0, y = 0, width = 24, height = 2
        properties = {
          markdown = "## Escola Tech — site de matriculas\nALB `tcc-alb` · Auto Scaling `tcc-asg-web` (min. 2, max. 6, CPU alvo 50%) · 00h encolhe para 1, 07h volta para 2"
        }
      },
      {
        type = "metric", x = 0, y = 2, width = 12, height = 6
        properties = {
          title   = "CPU media do grupo (%)"
          region  = var.regiao
          view    = "timeSeries"
          stat    = "Average"
          period  = 60
          metrics = [["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", local.asg, { label = "CPU media" }]]
          yAxis   = { left = { min = 0, max = 100 } }
          annotations = {
            horizontal = [
              { label = "Alvo do Auto Scaling (50%)", value = var.cpu_alvo },
              { label = "Alarme de CPU alta (80%)", value = 80, color = "#d62728" }
            ]
          }
        }
      },
      {
        type = "metric", x = 12, y = 2, width = 12, height = 6
        properties = {
          title  = "Instancias no Auto Scaling"
          region = var.regiao
          view   = "timeSeries"
          stat   = "Average"
          period = 60
          metrics = [
            ["AWS/AutoScaling", "GroupInServiceInstances", "AutoScalingGroupName", local.asg, { label = "Em servico" }],
            ["AWS/AutoScaling", "GroupDesiredCapacity", "AutoScalingGroupName", local.asg, { label = "Desejadas" }],
            ["AWS/AutoScaling", "GroupPendingInstances", "AutoScalingGroupName", local.asg, { label = "Iniciando" }]
          ]
          yAxis = { left = { min = 0, max = 7 } }
        }
      },
      {
        type = "metric", x = 0, y = 8, width = 8, height = 6
        properties = {
          title  = "Saude no target group"
          region = var.regiao
          view   = "timeSeries"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", local.tg_id, "LoadBalancer", local.alb_id, { stat = "Minimum", label = "Saudaveis", color = "#2ca02c" }],
            ["AWS/ApplicationELB", "UnHealthyHostCount", "TargetGroup", local.tg_id, "LoadBalancer", local.alb_id, { stat = "Maximum", label = "Doentes", color = "#d62728" }]
          ]
          yAxis = { left = { min = 0 } }
        }
      },
      {
        type = "metric", x = 8, y = 8, width = 8, height = 6
        properties = {
          title   = "Requisicoes por minuto (ALB)"
          region  = var.regiao
          view    = "timeSeries"
          stat    = "Sum"
          period  = 60
          metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", local.alb_id, { label = "Requisicoes" }]]
          yAxis   = { left = { min = 0 } }
        }
      },
      {
        type = "metric", x = 16, y = 8, width = 8, height = 6
        properties = {
          title   = "Tempo de resposta p95 (segundos)"
          region  = var.regiao
          view    = "timeSeries"
          stat    = "p95"
          period  = 60
          metrics = [["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", local.alb_id, { label = "p95" }]]
          yAxis   = { left = { min = 0 } }
        }
      },
      {
        type = "metric", x = 0, y = 14, width = 12, height = 6
        properties = {
          title  = "Erros 5xx"
          region = var.regiao
          view   = "timeSeries"
          stat   = "Sum"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", local.alb_id, { label = "Gerados pelo ALB (502/503)" }],
            ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", local.alb_id, { label = "Gerados pelas EC2" }]
          ]
          yAxis = { left = { min = 0 } }
        }
      },
      {
        type = "alarm", x = 12, y = 14, width = 12, height = 6
        properties = {
          title = "Alarmes"
          alarms = [
            aws_cloudwatch_metric_alarm.site_fora.arn,
            aws_cloudwatch_metric_alarm.instancia_doente.arn,
            aws_cloudwatch_metric_alarm.erros_5xx.arn,
            aws_cloudwatch_metric_alarm.cpu_alta.arn
          ]
        }
      }
    ]
  })
}
