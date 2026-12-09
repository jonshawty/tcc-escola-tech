#!/usr/bin/env bash
# =============================================================================
# verificar.sh — Confere se o site está funcionando atrás do ALB
# =============================================================================
# Rodar de dentro de ~/escola-tech-tcc/infra depois do "terraform apply":
#   bash ../scripts/verificar.sh
#
# Mostra:
#   1. a saúde de cada instância no target group;
#   2. 10 chamadas ao /health. Se o ALB estiver balanceando, aparecem
#      instâncias (e AZs) diferentes nas respostas.
# =============================================================================
set -euo pipefail

URL=$(terraform output -raw url_do_site)
TG=$(terraform output -raw target_group_arn)

echo "== Saude das instancias no target group"
aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].{Instancia:Target.Id,Estado:TargetHealth.State,Motivo:TargetHealth.Reason}' \
  --output table

echo
echo "== 10 chamadas em $URL/health"
for i in $(seq 1 10); do
  curl -s --max-time 5 "$URL/health" || echo "(sem resposta)"
  echo
  sleep 1
done

echo
echo "Abra no navegador: $URL"
echo "O rodape mostra 'Servido por <instancia> (<AZ>)'. Recarregue algumas vezes."
