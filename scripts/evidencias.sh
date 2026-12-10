#!/usr/bin/env bash
# =============================================================================
# evidencias.sh — Gera um arquivo com as evidências de funcionamento
# =============================================================================
# Somente LEITURA. Rodar no CloudShell, de dentro de ~/tcc-escola-tech/infra:
#   bash ../scripts/evidencias.sh
#
# Resultado: evidencias-AAAAMMDD-HHMM.txt (baixar em Actions > Download file)
# Não contém senhas nem chaves. Contém IDs da conta: guardar na pasta do
# grupo, não no repositório público.
# =============================================================================
set -u
export AWS_REGION=us-east-1 AWS_PAGER=""
SAIDA="evidencias-$(date +%Y%m%d-%H%M).txt"
ASG=tcc-asg-web

secao() { printf '\n\n==================== %s ====================\n' "$1" >> "$SAIDA"; }
roda()  { printf '\n--- %s\n$ %s\n' "$1" "${*:2}" >> "$SAIDA"; "${@:2}" >> "$SAIDA" 2>&1 || echo "   (falhou)" >> "$SAIDA"; }

echo "Gerando $SAIDA ..."
echo "Evidencias TCC Escola Tech (Grupo 2) — $(date -u +%Y-%m-%dT%H:%MZ)" > "$SAIDA"

secao "1. TERRAFORM: CODIGO E AWS SINCRONIZADOS"
roda "Recursos gerenciados pelo Terraform" terraform state list
roda "Plan (esperado: No changes)" terraform plan -no-color -detailed-exitcode
roda "Saidas" terraform output

secao "2. LOAD BALANCER E SAUDE DAS INSTANCIAS"
TG=$(terraform output -raw target_group_arn 2>/dev/null)
URL=$(terraform output -raw url_do_site 2>/dev/null)
roda "Saude no target group" aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].{Instancia:Target.Id,Estado:TargetHealth.State}' --output table
roda "Configuracao do health check" aws elbv2 describe-target-groups --target-group-arns "$TG" \
  --query 'TargetGroups[0].{Caminho:HealthCheckPath,Intervalo:HealthCheckIntervalSeconds,Saudavel:HealthyThresholdCount,Doente:UnhealthyThresholdCount}' --output table

secao "3. BALANCEAMENTO ENTRE AZs (10 chamadas ao /health)"
printf '\n$ curl %s/health (x10)\n' "$URL" >> "$SAIDA"
for i in $(seq 1 10); do curl -s --max-time 5 "$URL/health" >> "$SAIDA"; echo >> "$SAIDA"; sleep 1; done

secao "4. AUTO SCALING"
roda "Grupo" aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
  --query 'AutoScalingGroups[0].{Min:MinSize,Desejado:DesiredCapacity,Max:MaxSize,HealthCheck:HealthCheckType,Subnets:VPCZoneIdentifier}' --output table
roda "Instancias por AZ" aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
  --query 'AutoScalingGroups[0].Instances[].{Instancia:InstanceId,AZ:AvailabilityZone,Saude:HealthStatus,Estado:LifecycleState}' --output table
roda "Politica de CPU" aws autoscaling describe-policies --auto-scaling-group-name "$ASG" \
  --query 'ScalingPolicies[].{Nome:PolicyName,Tipo:PolicyType,Alvo:TargetTrackingConfiguration.TargetValue}' --output table
roda "Agendamentos (elasticidade por horario)" aws autoscaling describe-scheduled-actions --auto-scaling-group-name "$ASG" \
  --query 'ScheduledUpdateGroupActions[].{Nome:ScheduledActionName,Cron:Recurrence,Fuso:TimeZone,Min:MinSize,Max:MaxSize}' --output table
roda "Ultimas atividades do grupo" aws autoscaling describe-scaling-activities --auto-scaling-group-name "$ASG" --max-items 10 \
  --query 'Activities[].{Inicio:StartTime,Status:StatusCode,Descricao:Description}' --output table

secao "5. SEGURANCA"
roda "Regras dos Security Groups do projeto" aws ec2 describe-security-group-rules \
  --filters Name=group-id,Values=sg-09cc50901a62dce1a,sg-0ba35d95a12cf71e3 \
  --query 'SecurityGroupRules[].{SG:GroupId,Saida:IsEgress,Porta:FromPort,OrigemDestino:CidrIpv4||ReferencedGroupInfo.GroupId,Descricao:Description}' --output table
roda "Instancias: IMDSv2, IP publico e role" aws ec2 describe-instances \
  --filters Name=tag:Name,Values=tcc-web Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].{Instancia:InstanceId,IMDSv2:MetadataOptions.HttpTokens,IPPublico:PublicIpAddress,Role:IamInstanceProfile.Arn}' --output table
roda "Discos criptografados" aws ec2 describe-volumes \
  --filters Name=tag:Name,Values=tcc-web \
  --query 'Volumes[].{Volume:VolumeId,Criptografado:Encrypted,Tipo:VolumeType,GB:Size}' --output table
roda "Instancias gerenciadas pelo SSM (acesso sem SSH)" aws ssm describe-instance-information \
  --query 'InstanceInformationList[].{Instancia:InstanceId,Status:PingStatus,SO:PlatformName}' --output table

echo
echo "Pronto: $SAIDA"
