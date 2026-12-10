#!/usr/bin/env bash
# =============================================================================
# carga-http.sh — Gera muitas requisições no site (alunos acessando ao mesmo tempo)
# =============================================================================
# Uso: bash scripts/testes/carga-http.sh [minutos] [paralelo]   (padrão 3 e 40)
#
# Mostra no dashboard o gráfico de "Requisições por minuto" subindo e prova
# que o site responde 200 sob carga. Observação: o site é estático e o Nginx é
# muito eficiente, então esta carga sozinha dificilmente passa de 50% de CPU.
# Para ver o Auto Scaling crescer, use junto o estresse-cpu.sh.
# =============================================================================
source "$(dirname "$0")/comum.sh"

MIN=${1:-3}
PAR=${2:-40}
FIM=$((SECONDS + MIN * 60))
ARQ=$(mktemp)

echo "[$(agora)] Carga em $URL por $MIN min, $PAR requisicoes em paralelo..."
while [ $SECONDS -lt $FIM ]; do
  seq 1 "$PAR" | xargs -P "$PAR" -I{} \
    curl -s -o /dev/null -w '%{http_code}\n' --max-time 5 "$URL/" >> "$ARQ"
done

TOTAL=$(wc -l < "$ARQ")
echo "[$(agora)] Fim. $TOTAL requisicoes (~$((TOTAL / MIN)) por minuto)."
echo "Codigos HTTP:"; sort "$ARQ" | uniq -c | sed 's/^/   /'
rm -f "$ARQ"
