#!/usr/bin/env bash
# =============================================================================
# bootstrap.sh — Prepara o CloudShell para rodar o Terraform (rodar UMA vez)
# =============================================================================
# O que faz:
#   1. confere se você está na conta certa;
#   2. instala o Terraform na sua pasta pessoal (~/bin), que o CloudShell
#      mantém entre sessões;
#   3. configura o Terraform para guardar os plugins em /tmp (o provider da AWS
#      é grande e a pasta pessoal do CloudShell tem só 1 GB);
#   4. cria o bucket S3 onde fica o "state" do Terraform, com versionamento,
#      criptografia e bloqueio de acesso público.
#
# Pode rodar de novo sem problema: o que já existe é mantido.
# =============================================================================
set -euo pipefail

CONTA_ESPERADA="021453293573"
REGIAO="us-east-1"
BUCKET="tcc-tfstate-${CONTA_ESPERADA}"

echo "== 1/4 Conferindo a conta"
CONTA=$(aws sts get-caller-identity --query Account --output text)
if [ "$CONTA" != "$CONTA_ESPERADA" ]; then
  echo "ERRO: logado na conta $CONTA, esperado $CONTA_ESPERADA. Nada foi feito."
  exit 1
fi
echo "   ok: conta $CONTA"

echo "== 2/4 Instalando o Terraform em ~/bin"
mkdir -p "$HOME/bin"
if [ -x "$HOME/bin/terraform" ]; then
  echo "   ja instalado: $("$HOME/bin/terraform" version | head -1)"
else
  case "$(uname -m)" in
    x86_64)  ARQ=amd64 ;;
    aarch64) ARQ=arm64 ;;
    *) echo "Arquitetura nao suportada: $(uname -m)"; exit 1 ;;
  esac
  VERSAO=$(curl -fsSL https://checkpoint-api.hashicorp.com/v1/check/terraform \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["current_version"])')
  echo "   baixando Terraform $VERSAO ($ARQ)"
  curl -fsSLo /tmp/terraform.zip \
    "https://releases.hashicorp.com/terraform/${VERSAO}/terraform_${VERSAO}_linux_${ARQ}.zip"
  unzip -o -q /tmp/terraform.zip terraform -d "$HOME/bin"
  rm -f /tmp/terraform.zip
  echo "   instalado: $("$HOME/bin/terraform" version | head -1)"
fi

echo "== 3/4 Configurando o terminal"
# Adiciona ao ~/.bashrc só se ainda não estiver lá.
grep -q 'TCC-TERRAFORM' "$HOME/.bashrc" 2>/dev/null || cat >> "$HOME/.bashrc" <<'EOF'

# TCC-TERRAFORM
export PATH="$HOME/bin:$PATH"
export TF_DATA_DIR=/tmp/tcc-terraform   # plugins em /tmp (pasta pessoal tem 1 GB)
export AWS_REGION=us-east-1
EOF
echo "   ok (abra um terminal novo ou rode: source ~/.bashrc)"

echo "== 4/4 Bucket do state: $BUCKET"
if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "   bucket ja existe"
else
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGIAO" >/dev/null
  echo "   bucket criado"
fi

# Versionamento: guarda versões antigas do state (dá para voltar se corromper).
aws s3api put-bucket-versioning --bucket "$BUCKET" \
  --versioning-configuration Status=Enabled

# Ninguém de fora acessa o state (ele descreve toda a infraestrutura).
aws s3api put-public-access-block --bucket "$BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# Criptografia padrão (SSE-S3).
aws s3api put-bucket-encryption --bucket "$BUCKET" \
  --server-side-encryption-configuration \
  '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'

aws s3api put-bucket-tagging --bucket "$BUCKET" --tagging \
  'TagSet=[{Key=Projeto,Value=escola-tech},{Key=Ambiente,Value=tcc},{Key=Grupo,Value=grupo-2},{Key=GerenciadoPor,Value=bootstrap}]'

echo "   versionamento, criptografia e bloqueio publico configurados"
echo
echo "Pronto. Proximo passo:"
echo "  source ~/.bashrc"
echo "  cd ~/escola-tech-tcc/infra && terraform init"
