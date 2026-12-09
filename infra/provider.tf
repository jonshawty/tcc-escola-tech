# =============================================================================
# provider.tf — Conexão com a AWS
# =============================================================================
# O "provider" é o plugin que traduz o código Terraform em chamadas à API da AWS.
#
# - region: tudo é criado em us-east-1 (Norte da Virgínia);
# - allowed_account_ids: trava de segurança. Se alguém rodar isto logado em
#   outra conta AWS, o Terraform se recusa a continuar;
# - default_tags: etiquetas colocadas AUTOMATICAMENTE em todos os recursos.
#   Servem para filtrar o custo do projeto e saber quem criou o quê.
# =============================================================================

provider "aws" {
  region              = var.regiao
  allowed_account_ids = ["021453293573"]

  default_tags {
    tags = local.tags_padrao
  }
}

locals {
  # Tags sem acento: alguns serviços da AWS recusam caracteres acentuados.
  tags_padrao = {
    Projeto       = "escola-tech"
    Ambiente      = "tcc"
    Grupo         = "grupo-2"
    GerenciadoPor = "terraform"
  }
}
