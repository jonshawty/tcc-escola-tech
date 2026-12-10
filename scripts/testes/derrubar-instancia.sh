#!/usr/bin/env bash
# =============================================================================
# derrubar-instancia.sh — Uma EC2 para de responder. O site cai? Quanto tempo
# até o Auto Scaling repor?
# =============================================================================
# Uso: bash scripts/testes/derrubar-instancia.sh [instance-id]
#      (sem argumento, escolhe a primeira em serviço)
#
# Como funciona: pelo SSM, PARA O NGINX da instância (a máquina continua
# ligada, mas o site nela morre — como num travamento real). O ALB percebe
# pelo /health, tira a instância do tráfego, e o Auto Scaling (health check
# do tipo ELB) a substitui por uma nova.
#
# O script mede cada etapa e, ao mesmo tempo, chama o site 1 vez por segundo
# para provar que ele NÃO saiu do ar. Resultado = números para o slide 13 (RTO).
# =============================================================================
source "$(dirname "$0")/comum.sh"

checar_pronto
ALVO=${1:-$(instancias_em_servico | head -1 | awk '{print $1}')}
INICIAL=$(saudaveis)
SONDA=$(mktemp)

echo "[$(agora)] Instancia alvo: $ALVO   (saudaveis antes: $INICIAL)"
sonda_iniciar "$SONDA"
T0=$SECONDS
ssm_rodar "systemctl stop nginx" "$ALVO" > /dev/null
echo "[$(agora)] Nginx parado em $ALVO. Aguardando o ALB perceber..."

T_DETECT=""; T_SAIU=""; T_NOVA=""
while [ $((SECONDS - T0)) -lt 900 ]; do
  EST=$(estado_no_alb "$ALVO")
  if [ -z "$T_DETECT" ] && [ "$EST" != "healthy" ]; then
    T_DETECT=$((SECONDS - T0)); echo "[$(agora)] +${T_DETECT}s ALB marcou $ALVO como: $EST"
  fi
  if [ -n "$T_DETECT" ] && [ -z "$T_SAIU" ] && ! instancias_em_servico | grep -q "$ALVO"; then
    T_SAIU=$((SECONDS - T0)); echo "[$(agora)] +${T_SAIU}s Auto Scaling retirou $ALVO e lancou a substituta"
  fi
  if [ -n "$T_SAIU" ] && [ "$(saudaveis)" -ge "$INICIAL" ]; then
    T_NOVA=$((SECONDS - T0)); echo "[$(agora)] +${T_NOVA}s Substituta saudavel. Grupo de volta a $INICIAL."
    break
  fi
  sleep 5
done

echo
sonda_parar
echo
echo "===== RESUMO (para o slide de recuperacao) ====="
echo "Deteccao da falha pelo ALB : ${T_DETECT:-?} s"
echo "Inicio da substituicao     : ${T_SAIU:-?} s"
echo "Recuperacao completa (RTO) : ${T_NOVA:-nao concluiu em 15 min} s"
rm -f "$SONDA"
