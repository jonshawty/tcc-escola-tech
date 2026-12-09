# =============================================================================
# alb.tf — Application Load Balancer (o "recepcionista" do case)
# =============================================================================
# O ALB é a única porta pública do site:
# - fica nas DUAS subnets públicas (1a e 1b): se uma AZ cair, segue na outra;
# - distribui os acessos entre as EC2 registradas no target group;
# - consulta o /health de cada EC2. Se uma parar de responder, ele para de
#   mandar alunos para ela, e o Auto Scaling a substitui.
#
# HTTPS: exige um certificado do ACM e um domínio próprio. Sem domínio, o
# listener é só HTTP (porta 80). O SG já deixa a 443 pronta para essa evolução.
# =============================================================================

resource "aws_lb" "web" {
  name               = "tcc-alb"
  internal           = false # voltado para a internet
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = [aws_subnet.publica1.id, aws_subnet.publica2.id]

  # Descarta requisições com cabeçalhos HTTP malformados (boa prática de segurança).
  drop_invalid_header_fields = true

  tags = { Name = "tcc-alb" }
}

# ---------------------------------------------------------------- Target group
# O "grupo de destino": a lista de EC2 que recebem tráfego. Quem registra e
# remove instâncias aqui é o Auto Scaling, automaticamente.
resource "aws_lb_target_group" "web" {
  name        = "tcc-tg-web"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  target_type = "instance"

  # Ao remover uma instância, espera 30 s para terminar as requisições em
  # andamento (o padrão é 300 s; 30 deixa a demo mais rápida).
  deregistration_delay = 30

  # Health check: a cada 15 s o ALB chama /health em cada instância.
  # 2 respostas 200 seguidas = saudável; 2 falhas seguidas = doente.
  # Tempo para detectar uma falha: cerca de 30 segundos.
  health_check {
    enabled             = true
    path                = "/health"
    protocol            = "HTTP"
    port                = "traffic-port"
    matcher             = "200"
    interval            = 15
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = { Name = "tcc-tg-web" }
}

# ---------------------------------------------------------------- Listener
# "Escuta" a porta 80 do ALB e encaminha tudo para o target group.
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }

  tags = { Name = "tcc-listener-http" }
}
