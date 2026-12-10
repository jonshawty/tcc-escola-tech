#!/usr/bin/env bash
# =============================================================================
# restaurar.sh — Para qualquer estresse e religa o Nginx em todas as instâncias
# =============================================================================
# Uso: bash scripts/testes/restaurar.sh
# Use se um teste foi interrompido no meio ou para encerrar o estresse antes.
# Instâncias já marcadas como doentes serão substituídas pelo Auto Scaling de
# qualquer forma; as demais voltam ao normal na hora.
# =============================================================================
source "$(dirname "$0")/comum.sh"

IDS=$(instancias_em_servico | awk '{print $1}')
echo "[$(agora)] Restaurando: $IDS"
ssm_rodar "pkill -x yes || true; systemctl start nginx" $IDS > /dev/null
sleep 20
echo "[$(agora)] Saudaveis agora: $(saudaveis)"
