#!/usr/bin/env bash
# Fase 0 — Inventário da conta AWS (TCC Escola Tech, Grupo 2)
# Somente LEITURA: não cria, altera nem apaga nada.
# Não imprime user data, chaves nem senhas (só indica se existe user data).
#
# Uso no CloudShell (região us-east-1):
#   bash inventario.sh
# Resultado: inventario-AAAAMMDD-HHMM.txt

set -u
export AWS_REGION=us-east-1
export AWS_DEFAULT_REGION=us-east-1
export AWS_PAGER=""
SAIDA="inventario-$(date +%Y%m%d-%H%M).txt"

secao() { printf '\n\n==================== %s ====================\n' "$1" | tee -a "$SAIDA"; }
roda()  {
  # $1 = título curto; resto = comando
  local titulo="$1"; shift
  printf '\n--- %s\n' "$titulo" >> "$SAIDA"
  if ! "$@" >> "$SAIDA" 2>&1; then
    echo "   (falhou: veja a mensagem acima no arquivo)" >> "$SAIDA"
  fi
}

echo "Gerando $SAIDA ..."
echo "Inventário gerado em $(date -u +%Y-%m-%dT%H:%MZ) — região padrão us-east-1" > "$SAIDA"

secao "IDENTIDADE"
roda "Quem está rodando" aws sts get-caller-identity --query '{Conta:Account,Arn:Arn}' --output table

secao "REDE"
roda "VPCs" aws ec2 describe-vpcs \
  --query 'Vpcs[].{VPC:VpcId,CIDR:CidrBlock,Padrao:IsDefault,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "Subnets" aws ec2 describe-subnets \
  --query 'Subnets[].{Subnet:SubnetId,VPC:VpcId,CIDR:CidrBlock,AZ:AvailabilityZone,IPPublicoAuto:MapPublicIpOnLaunch,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "Internet Gateways" aws ec2 describe-internet-gateways \
  --query 'InternetGateways[].{IGW:InternetGatewayId,VPC:Attachments[0].VpcId,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "NAT Gateways (cobram por hora!)" aws ec2 describe-nat-gateways \
  --query 'NatGateways[].{NAT:NatGatewayId,Estado:State,Subnet:SubnetId,VPC:VpcId}' --output table
roda "Elastic IPs (cobram se sobrarem)" aws ec2 describe-addresses \
  --query 'Addresses[].{IP:PublicIp,Alocacao:AllocationId,Associado:AssociationId}' --output table
roda "Route tables" aws ec2 describe-route-tables \
  --query 'RouteTables[].{RT:RouteTableId,VPC:VpcId,Nome:Tags[?Key==`Name`]|[0].Value,Subnets:join(`,`,Associations[].SubnetId||`[]`),Rotas:join(` | `,Routes[].join(`->`,[DestinationCidrBlock||`?`,GatewayId||NatGatewayId||`local`]))}' --output json
roda "VPC endpoints" aws ec2 describe-vpc-endpoints \
  --query 'VpcEndpoints[].{Endpoint:VpcEndpointId,Servico:ServiceName,Tipo:VpcEndpointType,VPC:VpcId}' --output table

secao "SECURITY GROUPS"
roda "Security Groups" aws ec2 describe-security-groups \
  --query 'SecurityGroups[].{SG:GroupId,Nome:GroupName,VPC:VpcId,Descricao:Description}' --output table
roda "Regras de todos os SGs" aws ec2 describe-security-group-rules \
  --query 'SecurityGroupRules[].{SG:GroupId,Saida:IsEgress,Proto:IpProtocol,De:FromPort,Ate:ToPort,Origem:CidrIpv4||ReferencedGroupInfo.GroupId,Desc:Description}' --output table

secao "EC2"
roda "Instâncias" aws ec2 describe-instances \
  --query 'Reservations[].Instances[].{ID:InstanceId,Estado:State.Name,Tipo:InstanceType,AZ:Placement.AvailabilityZone,Subnet:SubnetId,AMI:ImageId,SGs:join(`,`,SecurityGroups[].GroupId),Perfil:IamInstanceProfile.Arn,IPPublico:PublicIpAddress,IMDSv2:MetadataOptions.HttpTokens,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "Key pairs (só nomes)" aws ec2 describe-key-pairs --query 'KeyPairs[].KeyName' --output table
roda "Launch Templates" aws ec2 describe-launch-templates \
  --query 'LaunchTemplates[].{ID:LaunchTemplateId,Nome:LaunchTemplateName,Padrao:DefaultVersionNumber,Ultima:LatestVersionNumber}' --output table
for LT in $(aws ec2 describe-launch-templates --query 'LaunchTemplates[].LaunchTemplateId' --output text 2>/dev/null); do
  roda "Launch Template $LT (última versão, SEM o conteúdo do user data)" aws ec2 describe-launch-template-versions \
    --launch-template-id "$LT" --versions '$Latest' \
    --query 'LaunchTemplateVersions[0].{Versao:VersionNumber,AMI:LaunchTemplateData.ImageId,Tipo:LaunchTemplateData.InstanceType,SGs:LaunchTemplateData.SecurityGroupIds,PerfilIAM:LaunchTemplateData.IamInstanceProfile,KeyPair:LaunchTemplateData.KeyName,IMDS:LaunchTemplateData.MetadataOptions,RedeIPPublico:LaunchTemplateData.NetworkInterfaces[0].AssociatePublicIpAddress,TemUserData:LaunchTemplateData.UserData!=null}' --output json
done

secao "LOAD BALANCER"
roda "Load Balancers" aws elbv2 describe-load-balancers \
  --query 'LoadBalancers[].{Nome:LoadBalancerName,Tipo:Type,Esquema:Scheme,DNS:DNSName,VPC:VpcId,SGs:join(`,`,SecurityGroups||`[]`),Subnets:join(`,`,AvailabilityZones[].SubnetId),ARN:LoadBalancerArn}' --output json
for LB in $(aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerArn' --output text 2>/dev/null); do
  roda "Listeners de $LB" aws elbv2 describe-listeners --load-balancer-arn "$LB" \
    --query 'Listeners[].{Porta:Port,Protocolo:Protocol,Certificado:Certificates[0].CertificateArn,Acao:DefaultActions[0].Type,Destino:DefaultActions[0].TargetGroupArn}' --output table
done
roda "Target Groups e health check" aws elbv2 describe-target-groups \
  --query 'TargetGroups[].{Nome:TargetGroupName,Porta:Port,Proto:Protocol,VPC:VpcId,HC_Path:HealthCheckPath,HC_Intervalo:HealthCheckIntervalSeconds,HC_Saudavel:HealthyThresholdCount,HC_Doente:UnhealthyThresholdCount,HC_Codigos:Matcher.HttpCode,ARN:TargetGroupArn}' --output json
for TG in $(aws elbv2 describe-target-groups --query 'TargetGroups[].TargetGroupArn' --output text 2>/dev/null); do
  roda "Saúde dos alvos de $TG" aws elbv2 describe-target-health --target-group-arn "$TG" \
    --query 'TargetHealthDescriptions[].{Alvo:Target.Id,Porta:Target.Port,Estado:TargetHealth.State,Motivo:TargetHealth.Reason}' --output table
done

secao "AUTO SCALING"
roda "Auto Scaling Groups" aws autoscaling describe-auto-scaling-groups \
  --query 'AutoScalingGroups[].{Nome:AutoScalingGroupName,Min:MinSize,Desejado:DesiredCapacity,Max:MaxSize,LaunchTemplate:LaunchTemplate||MixedInstancesPolicy.LaunchTemplate.LaunchTemplateSpecification,Subnets:VPCZoneIdentifier,TargetGroups:TargetGroupARNs,TipoHealthCheck:HealthCheckType,Carencia:HealthCheckGracePeriod,Metricas:EnabledMetrics[].Metric,Instancias:Instances[].[InstanceId,AvailabilityZone,HealthStatus,LifecycleState]}' --output json
roda "Políticas de scaling" aws autoscaling describe-policies \
  --query 'ScalingPolicies[].{Grupo:AutoScalingGroupName,Nome:PolicyName,Tipo:PolicyType,Alvo:TargetTrackingConfiguration}' --output json
roda "Ações agendadas" aws autoscaling describe-scheduled-actions \
  --query 'ScheduledUpdateGroupActions[].{Grupo:AutoScalingGroupName,Nome:ScheduledActionName,Cron:Recurrence,Fuso:TimeZone,Min:MinSize,Desejado:DesiredCapacity,Max:MaxSize}' --output table

secao "MONITORAMENTO"
roda "Alarmes" aws cloudwatch describe-alarms \
  --query 'MetricAlarms[].{Nome:AlarmName,Metrica:MetricName,Estat:Statistic,Comparacao:ComparisonOperator,Limite:Threshold,Periodos:EvaluationPeriods,Estado:StateValue,Acoes:AlarmActions}' --output json
roda "Dashboards" aws cloudwatch list-dashboards --query 'DashboardEntries[].DashboardName' --output table
roda "Tópicos SNS" aws sns list-topics --query 'Topics[].TopicArn' --output table

secao "OUTROS"
roda "Stacks do CloudFormation" aws cloudformation list-stacks \
  --stack-status-filter CREATE_COMPLETE UPDATE_COMPLETE ROLLBACK_COMPLETE CREATE_FAILED UPDATE_ROLLBACK_COMPLETE \
  --query 'StackSummaries[].{Nome:StackName,Estado:StackStatus}' --output table
roda "Buckets S3 (só nomes)" aws s3api list-buckets --query 'Buckets[].Name' --output table
roda "Role TCC-EC2-Role: policies anexadas" aws iam list-attached-role-policies --role-name TCC-EC2-Role --output table
roda "Instance profiles da TCC-EC2-Role" aws iam list-instance-profiles-for-role --role-name TCC-EC2-Role \
  --query 'InstanceProfiles[].InstanceProfileName' --output table

secao "RECURSOS ESQUECIDOS EM OUTRAS REGIÕES"
echo "(instâncias, NAT Gateways e Load Balancers fora de us-east-1)" >> "$SAIDA"
for R in $(aws ec2 describe-regions --query 'Regions[].RegionName' --output text 2>/dev/null); do
  [ "$R" = "us-east-1" ] && continue
  I=$(aws ec2 describe-instances --region "$R" --filters Name=instance-state-name,Values=pending,running,stopping,stopped --query 'length(Reservations[].Instances[])' --output text 2>/dev/null || echo "?")
  N=$(aws ec2 describe-nat-gateways --region "$R" --filter Name=state,Values=available,pending --query 'length(NatGateways)' --output text 2>/dev/null || echo "?")
  L=$(aws elbv2 describe-load-balancers --region "$R" --query 'length(LoadBalancers)' --output text 2>/dev/null || echo "?")
  if [ "$I" != "0" ] || [ "$N" != "0" ] || [ "$L" != "0" ]; then
    echo "  $R -> instâncias: $I | NAT: $N | load balancers: $L" >> "$SAIDA"
  fi
done
echo "  (fim da varredura; se não apareceu nenhuma região acima, está tudo limpo)" >> "$SAIDA"

echo
echo "Pronto: $SAIDA"
echo "Baixe em Actions > Download file e envie o arquivo. Ele não contém senhas, chaves nem user data."
