# =============================================================================
# asg.tf — Auto Scaling Group + elasticidade
# =============================================================================
# O Auto Scaling Group (ASG) mantém a quantidade certa de servidores:
#
# 1. RESILIÊNCIA: as instâncias ficam nas duas subnets privadas (1a e 1b).
#    Se uma instância falhar no health check do ALB, o ASG a substitui.
#    Se uma AZ inteira cair, o ASG lança as substitutas na AZ que sobrou.
#
# 2. ESCALABILIDADE POR DEMANDA (target tracking): o ASG tenta manter a CPU
#    média em var.cpu_alvo (50%). Pico de acessos -> CPU sobe -> mais
#    instâncias. Acesso caiu -> CPU baixa -> remove instâncias.
#    A AWS cria sozinha os alarmes do CloudWatch para isso.
#
# 3. ELASTICIDADE POR HORÁRIO (pedido explícito do case): de madrugada o grupo
#    "encolhe" para economizar; de manhã volta ao tamanho normal.
#
# Quando o Launch Template muda (ex.: nova versão do site ou da AMI), o
# "instance refresh" troca as instâncias aos poucos, mantendo pelo menos 50%
# delas saudáveis: o site não sai do ar durante a atualização.
# =============================================================================

resource "aws_autoscaling_group" "web" {
  name = "tcc-asg-web"

  min_size         = var.asg_minimo
  max_size         = var.asg_maximo
  desired_capacity = var.asg_desejado

  # Onde as instâncias nascem: subnets PRIVADAS, uma em cada AZ.
  vpc_zone_identifier = [aws_subnet.privada1.id, aws_subnet.privada2.id]

  # Registra automaticamente as instâncias no target group do ALB.
  target_group_arns = [aws_lb_target_group.web.arn]

  # "ELB": a instância é considerada doente se falhar no health check do ALB
  # (e não só se a máquina travar). É isso que faz o ASG substituir um
  # servidor cujo site parou de responder.
  health_check_type = "ELB"

  # Tempo de carência para a instância nova instalar o Nginx e o site antes
  # de começar a ser avaliada.
  health_check_grace_period = 180
  default_instance_warmup   = 120

  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }

  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = 50
      instance_warmup        = 120
    }
  }

  # Métricas do grupo no CloudWatch (usadas no dashboard da Fase 4). Gratuitas.
  enabled_metrics = [
    "GroupMinSize",
    "GroupMaxSize",
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupPendingInstances",
    "GroupTerminatingInstances",
    "GroupTotalInstances",
  ]

  tag {
    key                 = "Name"
    value               = "tcc-web"
    propagate_at_launch = true
  }

  lifecycle {
    # A quantidade atual é decidida pelo próprio ASG (CPU e horários). Sem esta
    # linha, cada "apply" voltaria o grupo para o valor inicial.
    ignore_changes = [desired_capacity]
  }
}

# ---------------------------------------------------------------- Por demanda (CPU)
resource "aws_autoscaling_policy" "cpu" {
  name                   = "tcc-cpu-alvo"
  autoscaling_group_name = aws_autoscaling_group.web.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = var.cpu_alvo
  }
}

# ---------------------------------------------------------------- Por horário
# Madrugada (00:00 em Brasília): encolhe para 1 instância.
# Trade-off assumido: com pouquíssimo acesso, aceitamos ficar sem redundância
# por algumas horas em troca de economia. Se o tráfego subir, a política de
# CPU ainda pode crescer até var.madrugada_maximo.
resource "aws_autoscaling_schedule" "madrugada" {
  scheduled_action_name  = "tcc-encolher-madrugada"
  autoscaling_group_name = aws_autoscaling_group.web.name
  recurrence             = var.horario_madrugada
  time_zone              = var.fuso_horario
  min_size               = var.madrugada_minimo
  max_size               = var.madrugada_maximo
  desired_capacity       = var.madrugada_minimo
}

# Manhã (07:00 em Brasília): volta para 2 instâncias (uma por AZ), podendo
# crescer até 6 no pico das campanhas.
resource "aws_autoscaling_schedule" "comercial" {
  scheduled_action_name  = "tcc-esticar-manha"
  autoscaling_group_name = aws_autoscaling_group.web.name
  recurrence             = var.horario_comercial
  time_zone              = var.fuso_horario
  min_size               = var.asg_minimo
  max_size               = var.asg_maximo
  desired_capacity       = var.asg_desejado
}
