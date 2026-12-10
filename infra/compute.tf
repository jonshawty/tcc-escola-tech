# =============================================================================
# compute.tf — Launch Template (a "receita" de cada servidor)
# =============================================================================
# O Auto Scaling não sabe criar um servidor sozinho: ele segue esta receita.
# Toda instância nova nasce igual, com:
# - sistema Amazon Linux 2023 (imagem oficial mais recente da AWS);
# - tamanho definido em var.tipo_instancia;
# - SG das EC2 (só aceita o ALB);
# - a role tcc-ec2-role (acesso via SSM);
# - IMDSv2 obrigatório (proteção contra roubo de credenciais via metadata);
# - disco criptografado;
# - o script user-data.sh.tftpl, que instala o Nginx e o site sozinho.
#
# Cada alteração aqui gera uma NOVA VERSÃO do template, e o Auto Scaling troca
# as instâncias aos poucos (instance refresh, em asg.tf), sem derrubar o site.
# =============================================================================

# AMI (imagem do sistema) FIXA, definida em var.ami_id.
#
# Antes o código usava sempre "a mais recente" do Amazon Linux 2023. Em 10/12 a
# AWS publicou uma imagem nova e o "terraform plan" passou a querer trocar as
# instâncias sozinho. Para que nada mude sem decisão do grupo (code freeze e
# testes), a imagem agora é fixa. Para atualizar: veja a saída
# "ami_mais_recente_disponivel", troque var.ami_id e rode plan/apply — o
# instance refresh troca as instâncias aos poucos, sem derrubar o site.
#
# Esta busca continua aqui só para INFORMAR qual é a imagem mais nova.
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

resource "aws_launch_template" "web" {
  name        = "tcc-lt-web"
  description = "Servidor web do site Escola Tech (Nginx)"

  image_id               = var.ami_id
  instance_type          = var.tipo_instancia
  vpc_security_group_ids = [aws_security_group.ec2.id]

  iam_instance_profile {
    name = aws_iam_instance_profile.ec2.name
  }

  # IMDSv2 obrigatório: o metadata só responde com token. Bloqueia uma classe
  # inteira de ataques (SSRF) que tentam roubar as credenciais da role.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  # Disco de 8 GB, gp3, criptografado e apagado junto com a instância.
  block_device_mappings {
    device_name = "/dev/xvda"

    ebs {
      volume_size           = 8
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  # O script roda na primeira inicialização de cada instância.
  user_data = base64encode(templatefile("${path.module}/user-data.sh.tftpl", {
    site_tarball_url = var.site_tarball_url
    site_pasta       = var.site_pasta
  }))

  # Cada mudança vira a versão padrão.
  update_default_version = true

  # Tags das instâncias e discos criados a partir do template.
  tag_specifications {
    resource_type = "instance"
    tags          = merge(local.tags_padrao, { Name = "tcc-web" })
  }

  tag_specifications {
    resource_type = "volume"
    tags          = merge(local.tags_padrao, { Name = "tcc-web" })
  }

  tags = { Name = "tcc-lt-web" }
}
