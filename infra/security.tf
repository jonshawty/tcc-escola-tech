# =============================================================================
# security.tf — Security Groups (firewalls virtuais)
# =============================================================================
# Os dois SGs JÁ EXISTEM e são importados (ver imports.tf).
#
# Regra de ouro do case: só o ALB é público. As EC2 aceitam tráfego APENAS
# vindo do SG do ALB, nunca direto da internet.
#
#   Aluno --80/443--> [tcc-sg-alb] ALB --80--> [tcc-sg-ec2] EC2
#
# Detalhes importantes:
# - "name" e "description" do SG NÃO podem mudar sem recriar o SG.
#   Por isso estão idênticos ao que existe hoje.
# - Descrições das regras SEM acento (a AWS recusa acentos).
# - Security Groups são "stateful": a resposta de uma conexão que entrou sai
#   automaticamente, sem precisar de regra de saída.
# =============================================================================

# ---------------------------------------------------------------- SG do ALB
resource "aws_security_group" "alb" {
  name        = "tcc-sg-alb"
  description = "Permite HTTP e HTTPS da internet para o ALB"
  vpc_id      = aws_vpc.main.id

  # Entrada: qualquer pessoa na internet pode acessar o site pelo ALB.
  ingress {
    description = "HTTP da internet para o ALB"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS da internet para o ALB"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Saída: o ALB precisa falar com as EC2 (porta 80) e fazer os health checks.
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "tcc-sg-alb" }
}

# ---------------------------------------------------------------- SG das EC2
resource "aws_security_group" "ec2" {
  name        = "tcc-sg-ec2"
  description = "Permite HTTP somente vindo do ALB"
  vpc_id      = aws_vpc.main.id

  # Entrada: SÓ o ALB. A origem é o SG do ALB, não um IP: qualquer nó do ALB
  # é aceito, mesmo que o IP dele mude, e todo o resto é bloqueado.
  ingress {
    description     = "HTTP somente vindo do ALB"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  # Saída: a EC2 precisa INICIAR conexões para fora (via NAT) para instalar o
  # Nginx, baixar o site do GitHub e falar com o Systems Manager (SSM).
  egress {
    description = "Atualizacoes, download do site e SSM"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Repositorios de pacotes"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "tcc-sg-ec2" }
}
