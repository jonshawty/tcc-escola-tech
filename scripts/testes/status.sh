#!/usr/bin/env bash
# =============================================================================
# status.sh — Acompanha o grupo ao vivo (a cada 10 s). Ctrl+C para sair.
# =============================================================================
# Uso: bash scripts/testes/status.sh
# Deixe rodando numa aba do CloudShell enquanto faz os testes em outra
# (no CloudShell: Actions > New tab).
# =============================================================================
source "$(dirname "$0")/comum.sh"

printf '%-9s %-9s %-10s %-11s %-8s %s\n' HORA DESEJADO EM_SERVICO SAUDAVEIS CPU_MED INSTANCIAS
while true; do
  INST=$(instancias_em_servico | awk '{printf "%s(%s) ", $1, substr($2,length($2))}')
  NSERV=$(instancias_em_servico | grep -c . )
  CPU=$(aws cloudwatch get-metric-statistics --namespace AWS/EC2 --metric-name CPUUtilization \
    --dimensions Name=AutoScalingGroupName,Value="$ASG" --statistics Average --period 60 \
    --start-time "$(date -u -d '-3 min' +%Y-%m-%dT%H:%M:%SZ)" --end-time "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    --query 'sort_by(Datapoints,&Timestamp)[-1].Average' --output text 2>/dev/null)
  [ "$CPU" = "None" ] && CPU="-" || CPU=$(printf '%.0f%%' "$CPU")
  printf '%-9s %-9s %-10s %-11s %-8s %s\n' "$(agora)" "$(desejado)" "$NSERV" "$(saudaveis)" "$CPU" "$INST"
  sleep 10
done
