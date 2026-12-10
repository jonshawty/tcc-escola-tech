#!/usr/bin/env bash
# =============================================================================
# comum.sh — Funções usadas por todos os scripts de teste (não rodar sozinho)
# =============================================================================
export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_PAGER=""

ASG=tcc-asg-web
TG_ARN=$(aws elbv2 describe-target-groups --names tcc-tg-web \
  --query 'TargetGroups[0].TargetGroupArn' --output text)
URL="http://$(aws elbv2 describe-load-balancers --names tcc-alb \
  --query 'LoadBalancers[0].DNSName' --output text)"

agora() { date +%H:%M:%S; }

# Lista "id az" das instâncias em serviço no Auto Scaling.
instancias_em_servico() {
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].[InstanceId,AvailabilityZone]' \
    --output text
}

# Quantas instâncias estão "healthy" no target group do ALB.
saudaveis() {
  aws elbv2 describe-target-health --target-group-arn "$TG_ARN" \
    --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])' --output text
}

# Estado de uma instância no target group (healthy, unhealthy, draining...).
estado_no_alb() {
  aws elbv2 describe-target-health --target-group-arn "$TG_ARN" \
    --targets Id="$1" --query 'TargetHealthDescriptions[0].TargetHealth.State' \
    --output text 2>/dev/null || echo "removida"
}

desejado() {
  aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
    --query 'AutoScalingGroups[0].DesiredCapacity' --output text
}

# Roda um comando de shell nas instâncias pelo SSM (sem SSH).
# Uso: ssm_rodar "comando" id1 id2 ...
ssm_rodar() {
  local cmd="$1"; shift
  local params
  params=$(python3 -c 'import json,sys; print(json.dumps({"commands":[sys.argv[1]]}))' "$cmd")
  aws ssm send-command --document-name AWS-RunShellScript \
    --instance-ids "$@" --parameters "$params" --comment "tcc-teste" \
    --query 'Command.CommandId' --output text
}

# Confere se o grupo está pronto para um teste (2 saudáveis).
checar_pronto() {
  local s; s=$(saudaveis)
  if [ "$s" -lt 2 ]; then
    echo "ATENCAO: so $s instancia(s) saudavel(is). Entre 00h e 07h o grupo fica com 1 de proposito."
    echo "Rode os testes depois das 07h, ou espere o grupo voltar a 2."
    read -r -p "Continuar mesmo assim? (s/N) " r
    [ "$r" = "s" ] || exit 1
  fi
}

# Sonda de disponibilidade: chama o site a cada 1 s e grava o código HTTP.
# Uso: sonda_iniciar arquivo ; ... ; sonda_parar
sonda_iniciar() {
  SONDA_ARQ="$1"; : > "$SONDA_ARQ"
  ( while true; do
      curl -s -o /dev/null -w '%{http_code}\n' --max-time 3 "$URL/" >> "$SONDA_ARQ" || echo 000 >> "$SONDA_ARQ"
      sleep 1
    done ) &
  SONDA_PID=$!
}

sonda_parar() {
  kill "$SONDA_PID" 2>/dev/null
  local total ok
  total=$(wc -l < "$SONDA_ARQ")
  ok=$(grep -c '^200$' "$SONDA_ARQ")
  echo "Disponibilidade durante o teste: $ok de $total chamadas com 200 OK ($(( total > 0 ? ok * 100 / total : 0 ))%)"
  echo "Codigos recebidos:"; sort "$SONDA_ARQ" | uniq -c | sed 's/^/   /'
}
