#!/usr/bin/env bash
# =============================================================================
# derrubar-az.sh — Simula a queda de uma Availability Zone inteira
# =============================================================================
# Uso: bash scripts/testes/derrubar-az.sh us-east-1a     (ou us-east-1b)
#
# Como funciona: para o Nginx de TODAS as instâncias da AZ escolhida. O ALB
# continua mandando os alunos só para a outra AZ, e o Auto Scaling repõe.
#
# Limitação real (dizer na apresentação): numa queda de verdade da us-east-1a,
# o NAT (que está lá) também cairia e as substitutas não conseguiriam baixar o
# site. Em produção teríamos um NAT por AZ. Este teste simula a falha das
# instâncias da AZ, não da rede inteira dela.
# =============================================================================
source "$(dirname "$0")/comum.sh"

AZ=${1:?Informe a AZ: us-east-1a ou us-east-1b}
checar_pronto
IDS=$(instancias_em_servico | awk -v az="$AZ" '$2==az {print $1}')
OUTRAS=$(instancias_em_servico | awk -v az="$AZ" '$2!=az {print $1}')

[ -z "$IDS" ] && { echo "Nenhuma instancia em $AZ."; exit 1; }
[ -z "$OUTRAS" ] && { echo "Nao ha instancias em outra AZ: o site cairia. Abortado."; exit 1; }

INICIAL=$(saudaveis)
SONDA=$(mktemp)
echo "[$(agora)] Derrubando $AZ: $IDS   (outras AZs seguem com: $OUTRAS)"
sonda_iniciar "$SONDA"
T0=$SECONDS
ssm_rodar "systemctl stop nginx" $IDS > /dev/null

T_DETECT=""; T_NOVA=""
while [ $((SECONDS - T0)) -lt 900 ]; do
  S=$(saudaveis)
  if [ -z "$T_DETECT" ] && [ "$S" -lt "$INICIAL" ]; then
    T_DETECT=$((SECONDS - T0)); echo "[$(agora)] +${T_DETECT}s ALB tirou a $AZ do trafego (saudaveis: $S)"
  fi
  if [ -n "$T_DETECT" ] && [ "$S" -ge "$INICIAL" ]; then
    T_NOVA=$((SECONDS - T0)); echo "[$(agora)] +${T_NOVA}s Capacidade restaurada ($S saudaveis)"
    break
  fi
  sleep 5
done

echo
sonda_parar
echo
echo "===== RESUMO ====="
echo "AZ derrubada               : $AZ"
echo "Deteccao pelo ALB          : ${T_DETECT:-?} s"
echo "Capacidade restaurada (RTO): ${T_NOVA:-nao concluiu em 15 min} s"
echo "Onde ficaram as instancias :"; instancias_em_servico | sed 's/^/   /'
rm -f "$SONDA"
