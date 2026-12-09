# =============================================================================
# iam.tf — Identidade das EC2 (role + instance profile)
# =============================================================================
# Uma EC2 não usa usuário e senha para falar com a AWS: ela "veste" uma ROLE.
# A role dá permissões temporárias, trocadas automaticamente, sem nenhuma
# chave guardada dentro do servidor.
#
# Esta role dá às EC2 apenas o necessário:
# - AmazonSSMManagedInstanceCore: permite o acesso pelo Session Manager
#   (terminal no navegador). Por isso o SG não tem porta 22 (SSH) aberta.
#
# Instance profile = o "crachá" que liga a role à instância.
# =============================================================================

# Quem pode usar a role: somente o serviço EC2.
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2" {
  name               = "tcc-ec2-role"
  description        = "Role das EC2 do site Escola Tech (acesso via SSM)"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
}

# Política gerenciada pela AWS para o Session Manager.
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ec2" {
  name = "tcc-ec2-profile"
  role = aws_iam_role.ec2.name
}
