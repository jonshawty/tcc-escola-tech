# =============================================================================
# versions.tf — Versões e onde o Terraform guarda o "estado"
# =============================================================================
# O Terraform precisa lembrar o que ele já criou na AWS. Essa memória se chama
# "state" (estado). Em vez de ficar num arquivo no CloudShell (que pode ser
# apagado), o state fica num bucket S3 criado pelo scripts/bootstrap.sh.
#
# - versionamento no bucket: se o state corromper, dá para voltar uma versão;
# - use_lockfile: impede duas pessoas de rodarem "apply" ao mesmo tempo.
# =============================================================================

terraform {
  # use_lockfile no backend S3 exige Terraform 1.10 ou mais novo
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0, < 7.0"
    }
    # Empacota o código da Lambda do painel (admin.tf) em .zip
    archive = {
      source  = "hashicorp/archive"
      version = ">= 2.4, < 3.0"
    }
  }

  backend "s3" {
    bucket       = "tcc-tfstate-021453293573"     # criado pelo bootstrap.sh
    key          = "escola-tech/terraform.tfstate" # caminho do arquivo no bucket
    region       = "us-east-1"
    encrypt      = true # state criptografado no S3
    use_lockfile = true # trava contra dois "apply" simultâneos
  }
}
