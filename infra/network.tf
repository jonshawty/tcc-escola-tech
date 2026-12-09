# =============================================================================
# network.tf — Rede (VPC, subnets, gateways e rotas)
# =============================================================================
# TODOS os recursos deste arquivo JÁ EXISTEM na AWS (foram criados no console).
# Eles NÃO serão recriados: o arquivo imports.tf diz ao Terraform "este recurso
# do código é aquele que já existe, com este ID".
#
# Por isso os valores aqui (CIDR, AZ, nomes) foram copiados EXATAMENTE do
# inventário da Fase 0. Se algum valor estiver diferente, o "terraform plan"
# mostra a diferença ANTES de mudar qualquer coisa.
#
# Desenho da rede (2 Availability Zones):
#
#                 Internet
#                    |
#              [Internet Gateway]
#                    |
#   us-east-1a       |        us-east-1b
#   publica1 10.0.1.0/24      publica2 10.0.2.0/24     <- ALB e NAT Gateway
#      |  [NAT Gateway]
#   privada1 10.0.11.0/24     privada2 10.0.12.0/24    <- servidores EC2
#
# As EC2 ficam nas subnets PRIVADAS: ninguém da internet chega nelas direto.
# Elas saem para a internet (baixar o site, atualizações) pelo NAT Gateway.
# =============================================================================

# ---------------------------------------------------------------- VPC
# A "rede particular" do projeto: 10.0.0.0/16 = 65.536 endereços internos.
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "tcc-vpc" }
}

# ---------------------------------------------------------------- Internet Gateway
# A "porta" entre a VPC e a internet. Só as subnets públicas usam direto.
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "tcc-igw" }
}

# ---------------------------------------------------------------- Subnets públicas
# map_public_ip_on_launch = true: o que nasce aqui ganha IP público.
# Aqui ficam o ALB (porta de entrada dos alunos) e o NAT Gateway.
resource "aws_subnet" "publica1" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "us-east-1a"
  map_public_ip_on_launch = true

  tags = { Name = "tcc-subnet-public1-us-east-1a" }
}

resource "aws_subnet" "publica2" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = "us-east-1b"
  map_public_ip_on_launch = true

  tags = { Name = "tcc-subnet-public2-us-east-1b" }
}

# ---------------------------------------------------------------- Subnets privadas
# Sem IP público. Aqui ficam os servidores (EC2).
resource "aws_subnet" "privada1" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.11.0/24"
  availability_zone       = "us-east-1a"
  map_public_ip_on_launch = false

  tags = { Name = "tcc-subnet-private1-us-east-1a" }
}

resource "aws_subnet" "privada2" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.12.0/24"
  availability_zone       = "us-east-1b"
  map_public_ip_on_launch = false

  tags = { Name = "tcc-subnet-private2-us-east-1b" }
}

# ---------------------------------------------------------------- NAT Gateway
# Permite que as EC2 privadas SAIAM para a internet sem poderem ser acessadas
# de fora. Precisa de um IP fixo (Elastic IP).
#
# ATENÇÃO: cobra por hora mesmo parado. Apagar no fim do projeto (terraform destroy).
# Limitação conhecida: um único NAT (em us-east-1a). Em produção teríamos um por AZ.
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = { Name = "tcc-eip-us-east-1a" }
}

resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.publica1.id

  tags = { Name = "tcc-nat-public1-us-east-1a" }

  depends_on = [aws_internet_gateway.main]
}

# ---------------------------------------------------------------- Rotas
# Uma route table diz "para onde vai o tráfego". A rota 10.0.0.0/16 (local)
# existe sempre e não precisa ser escrita.

# Pública: tudo que não é da VPC (0.0.0.0/0) sai pelo Internet Gateway.
resource "aws_route_table" "publica" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = { Name = "tcc-rtb-public" }
}

# Privadas: tudo que não é da VPC sai pelo NAT Gateway.
resource "aws_route_table" "privada1" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = { Name = "tcc-rtb-private1-us-east-1a" }
}

resource "aws_route_table" "privada2" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = { Name = "tcc-rtb-private2-us-east-1b" }
}

# Associações: qual subnet usa qual route table.
resource "aws_route_table_association" "publica1" {
  subnet_id      = aws_subnet.publica1.id
  route_table_id = aws_route_table.publica.id
}

resource "aws_route_table_association" "publica2" {
  subnet_id      = aws_subnet.publica2.id
  route_table_id = aws_route_table.publica.id
}

resource "aws_route_table_association" "privada1" {
  subnet_id      = aws_subnet.privada1.id
  route_table_id = aws_route_table.privada1.id
}

resource "aws_route_table_association" "privada2" {
  subnet_id      = aws_subnet.privada2.id
  route_table_id = aws_route_table.privada2.id
}

# Observação: a route table "principal" da VPC (tcc-rtb-main) não é usada por
# nenhuma subnet e foi deixada fora do Terraform de propósito.
