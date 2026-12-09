# =============================================================================
# imports.tf — Liga o código aos recursos que JÁ EXISTEM na AWS
# =============================================================================
# Cada bloco "import" diz: "o recurso <to> do código é o recurso <id> que já
# existe". No primeiro "terraform apply" o Terraform só REGISTRA esses recursos
# no state, sem recriá-los.
#
# IDs copiados do inventário da Fase 0 (09/12/2026).
#
# Depois do primeiro apply bem-sucedido, estes blocos podem ser apagados
# (o vínculo fica gravado no state). Deixá-los não causa problema.
# =============================================================================

# ---------------------------------------------------------------- Rede
import {
  to = aws_vpc.main
  id = "vpc-0d45e8e660bbf7181"
}

import {
  to = aws_internet_gateway.main
  id = "igw-07ee68ad127a00a15"
}

import {
  to = aws_subnet.publica1
  id = "subnet-05bd18fed0318bd7d"
}

import {
  to = aws_subnet.publica2
  id = "subnet-0d837ddd6fdd72e26"
}

import {
  to = aws_subnet.privada1
  id = "subnet-00fbb72c6ed4162bc"
}

import {
  to = aws_subnet.privada2
  id = "subnet-0999a0a65c4dfe224"
}

import {
  to = aws_eip.nat
  id = "eipalloc-0ffdb17255f57c774"
}

import {
  to = aws_nat_gateway.main
  id = "nat-090cd63ec16dc982c"
}

import {
  to = aws_route_table.publica
  id = "rtb-0da7f24de44dbc85d"
}

import {
  to = aws_route_table.privada1
  id = "rtb-00187eb5c266d5d72"
}

import {
  to = aws_route_table.privada2
  id = "rtb-0a57bb132ed2fafbf"
}

# Associação: o ID é "subnet/route-table"
import {
  to = aws_route_table_association.publica1
  id = "subnet-05bd18fed0318bd7d/rtb-0da7f24de44dbc85d"
}

import {
  to = aws_route_table_association.publica2
  id = "subnet-0d837ddd6fdd72e26/rtb-0da7f24de44dbc85d"
}

import {
  to = aws_route_table_association.privada1
  id = "subnet-00fbb72c6ed4162bc/rtb-00187eb5c266d5d72"
}

import {
  to = aws_route_table_association.privada2
  id = "subnet-0999a0a65c4dfe224/rtb-0a57bb132ed2fafbf"
}

# ---------------------------------------------------------------- Security Groups
import {
  to = aws_security_group.alb
  id = "sg-09cc50901a62dce1a"
}

import {
  to = aws_security_group.ec2
  id = "sg-0ba35d95a12cf71e3"
}
