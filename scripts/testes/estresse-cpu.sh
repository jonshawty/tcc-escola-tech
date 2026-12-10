#!/usr/bin/env bash
# =============================================================================
# estresse-cpu.sh — Simula o pico de uma campanha: força a CPU das EC2 a 100%
# =============================================================================
# Uso: bash scripts/testes/estresse-cpu.sh [minutos]   (padrão 8, máximo 15)
#
# Como funciona: pelo SSM (sem SSH), cada instância em serviço roda um "yes"
# por núcleo, com tempo limite. A CPU média passa do alvo de 50% e o Auto
# Scaling cria instâncias novas. Quando o tempo acaba, a CPU cai e o grupo
# encolhe sozinho (alguns minutos depois).
#
# O que observar (dashboard tcc-escola-tech ou status.sh):
#   ~1-3 min : CPU > 50% e alarme de escala dispara
#   ~3-6 min : "Desejadas" sobe e novas instâncias aparecem como "Iniciando"
#   depois   : novas instâncias ficam saudáveis; CPU média cai
#   fim      : após o estresse, o grupo volta a 2 (scale-in leva ~15 min)
#
# Para interromper antes: bash scripts/testes/restaurar.sh
# =============================================================================
source "$(dirname "$0")/comum.sh"

MIN=${1:-8}
[ "$MIN" -gt 15 ] && MIN=15
SEG=$((MIN * 60))

checar_pronto
IDS=$(instancias_em_servico | awk '{print $1}')
echo "[$(agora)] Estressando CPU por $MIN min em: $IDS"

CMD="nohup sh -c 'for i in \$(seq \$(nproc)); do timeout ${SEG} yes > /dev/null & done' > /dev/null 2>&1 &"
ssm_rodar "$CMD" $IDS > /dev/null && echo "[$(agora)] Comando enviado pelo SSM."

echo
echo "Acompanhe: bash scripts/testes/status.sh   (ou o dashboard tcc-escola-tech)"
echo "O estresse para sozinho as $(date -d "+$MIN min" +%H:%M)."
