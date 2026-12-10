#!/usr/bin/env bash
# =============================================================================
# validar.sh — Confere se a AWS bate com o Terraform (rede, DevOps, segurança)
# =============================================================================
# Somente LEITURA: não cria, altera nem apaga nada.
# Rodar no CloudShell, logado com MFA, de dentro da pasta infra/:
#   cd ~/tcc-escola-tech/infra && git pull && bash ../scripts/validar.sh
#
# Resultado: validacao-AAAAMMDD-HHMM.txt (baixar em Actions > Download file)
# Não imprime user data, chaves nem senhas.
# =============================================================================
set -u
export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_PAGER=""
SAIDA="validacao-$(date +%Y%m%d-%H%M).txt"

secao() { printf '\n\n==================== %s ====================\n' "$1" >> "$SAIDA"; }
roda()  {
  printf '\n--- %s\n' "$1" >> "$SAIDA"
  "${@:2}" >> "$SAIDA" 2>&1 || echo "   (falhou: ver mensagem acima)" >> "$SAIDA"
}

echo "Gerando $SAIDA (leva 1 a 2 minutos)..."
echo "Validacao TCC Escola Tech — $(date -u +%Y-%m-%dT%H:%MZ)" > "$SAIDA"
roda "Quem esta rodando" aws sts get-caller-identity --query '{Conta:Account,Arn:Arn}' --output table

# ----------------------------------------------------------------------------
secao "1. TERRAFORM x AWS"
if [ -f versions.tf ]; then
  terraform init -input=false -no-color >/dev/null 2>&1
  roda "Recursos no state" terraform state list
  printf '\n--- Plan (esperado: No changes)\n' >> "$SAIDA"
  terraform plan -no-color -input=false -lock=false >> "$SAIDA" 2>&1
  echo "   (codigo de saida do plan: $?)" >> "$SAIDA"
else
  echo "AVISO: rode este script de dentro da pasta infra/ para incluir o Terraform" >> "$SAIDA"
fi

# ----------------------------------------------------------------------------
secao "2. REDE"
roda "VPCs" aws ec2 describe-vpcs \
  --query 'Vpcs[].{VPC:VpcId,CIDR:CidrBlock,Padrao:IsDefault,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "Subnets" aws ec2 describe-subnets \
  --query 'Subnets[].{Subnet:SubnetId,VPC:VpcId,CIDR:CidrBlock,AZ:AvailabilityZone,IPPublico:MapPublicIpOnLaunch,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "Internet Gateways" aws ec2 describe-internet-gateways \
  --query 'InternetGateways[].{IGW:InternetGatewayId,VPC:Attachments[0].VpcId,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "NAT Gateways" aws ec2 describe-nat-gateways \
  --query 'NatGateways[].{NAT:NatGatewayId,Estado:State,Subnet:SubnetId,VPC:VpcId,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "Elastic IPs" aws ec2 describe-addresses \
  --query 'Addresses[].{IP:PublicIp,Alocacao:AllocationId,Associado:AssociationId,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "Route tables" aws ec2 describe-route-tables \
  --query 'RouteTables[].{RT:RouteTableId,VPC:VpcId,Nome:Tags[?Key==`Name`]|[0].Value,Principal:Associations[?Main]|[0].Main,Subnets:join(`,`,Associations[].SubnetId||`[]`)}' --output table
roda "Network ACLs (padrao = criada pela AWS)" aws ec2 describe-network-acls \
  --query 'NetworkAcls[].{NACL:NetworkAclId,VPC:VpcId,Padrao:IsDefault,Regras:length(Entries),Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "VPC endpoints" aws ec2 describe-vpc-endpoints \
  --query 'VpcEndpoints[].{Endpoint:VpcEndpointId,Servico:ServiceName,VPC:VpcId}' --output table

# ----------------------------------------------------------------------------
secao "3. SECURITY GROUPS (com uso de cada um)"
roda "Lista" aws ec2 describe-security-groups \
  --query 'SecurityGroups[].{SG:GroupId,Nome:GroupName,VPC:VpcId,Descricao:Description,TagName:Tags[?Key==`Name`]|[0].Value}' --output table
printf '\n--- Uso: interfaces de rede ligadas a cada SG (0 = ocioso)\n' >> "$SAIDA"
for SG in $(aws ec2 describe-security-groups --query 'SecurityGroups[].GroupId' --output text 2>/dev/null); do
  N=$(aws ec2 describe-network-interfaces --filters Name=group-id,Values="$SG" --query 'length(NetworkInterfaces)' --output text 2>/dev/null)
  QUEM=$(aws ec2 describe-network-interfaces --filters Name=group-id,Values="$SG" --query 'NetworkInterfaces[].Description' --output text 2>/dev/null | tr '\t' ';')
  REF=$(aws ec2 describe-security-group-rules --filters Name=referenced-group-info.group-id,Values="$SG" --query 'length(SecurityGroupRules)' --output text 2>/dev/null)
  echo "  $SG -> interfaces: $N | citado em regras de outros SGs: ${REF:-?} | usado por: ${QUEM:-nada}" >> "$SAIDA"
done
roda "Regras de todos os SGs" aws ec2 describe-security-group-rules \
  --query 'SecurityGroupRules[].{SG:GroupId,Saida:IsEgress,Proto:IpProtocol,De:FromPort,Ate:ToPort,Origem:CidrIpv4||ReferencedGroupInfo.GroupId,Desc:Description}' --output table

# ----------------------------------------------------------------------------
secao "4. LOAD BALANCER, AUTO SCALING E EC2"
roda "Load Balancers" aws elbv2 describe-load-balancers \
  --query 'LoadBalancers[].{Nome:LoadBalancerName,VPC:VpcId,Esquema:Scheme,SGs:join(`,`,SecurityGroups||`[]`),DNS:DNSName}' --output table
roda "Target Groups" aws elbv2 describe-target-groups \
  --query 'TargetGroups[].{Nome:TargetGroupName,VPC:VpcId,Porta:Port,HealthPath:HealthCheckPath,LBs:join(`,`,LoadBalancerArns||`[]`)}' --output table
for TG in $(aws elbv2 describe-target-groups --query 'TargetGroups[].TargetGroupArn' --output text 2>/dev/null); do
  roda "Saude dos alvos: ${TG##*/targetgroup/}" aws elbv2 describe-target-health --target-group-arn "$TG" \
    --query 'TargetHealthDescriptions[].{Instancia:Target.Id,Estado:TargetHealth.State}' --output table
done
roda "Auto Scaling Groups" aws autoscaling describe-auto-scaling-groups \
  --query 'AutoScalingGroups[].{Nome:AutoScalingGroupName,Min:MinSize,Desejado:DesiredCapacity,Max:MaxSize,LT:LaunchTemplate.LaunchTemplateName,Versao:LaunchTemplate.Version,Subnets:VPCZoneIdentifier}' --output table
roda "Atividades recentes do ASG (substituicoes, horarios)" aws autoscaling describe-scaling-activities --max-items 15 \
  --query 'Activities[].{Grupo:AutoScalingGroupName,Inicio:StartTime,Status:StatusCode,Descricao:Description}' --output table
roda "Politicas de scaling" aws autoscaling describe-policies \
  --query 'ScalingPolicies[].{Grupo:AutoScalingGroupName,Nome:PolicyName,Tipo:PolicyType}' --output table
roda "Agendamentos" aws autoscaling describe-scheduled-actions \
  --query 'ScheduledUpdateGroupActions[].{Grupo:AutoScalingGroupName,Nome:ScheduledActionName,Cron:Recurrence,Min:MinSize,Max:MaxSize}' --output table
roda "Launch Templates" aws ec2 describe-launch-templates \
  --query 'LaunchTemplates[].{ID:LaunchTemplateId,Nome:LaunchTemplateName,Padrao:DefaultVersionNumber,Ultima:LatestVersionNumber,CriadoPor:CreatedBy}' --output table
for LT in $(aws ec2 describe-launch-templates --query 'LaunchTemplates[].LaunchTemplateId' --output text 2>/dev/null); do
  roda "Versoes do $LT (sem user data)" aws ec2 describe-launch-template-versions --launch-template-id "$LT" \
    --query 'LaunchTemplateVersions[].{Versao:VersionNumber,Padrao:DefaultVersion,Criada:CreateTime,Por:CreatedBy,AMI:LaunchTemplateData.ImageId,Tipo:LaunchTemplateData.InstanceType}' --output table
done
roda "Instancias (todas, exceto terminadas)" aws ec2 describe-instances \
  --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].{ID:InstanceId,Estado:State.Name,AZ:Placement.AvailabilityZone,Subnet:SubnetId,IPPublico:PublicIpAddress,AMI:ImageId,Perfil:IamInstanceProfile.Arn,Nome:Tags[?Key==`Name`]|[0].Value}' --output table
roda "Tags das instancias" aws ec2 describe-instances \
  --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query 'Reservations[].Instances[].{ID:InstanceId,Tags:Tags}' --output json
roda "AMIs proprias (Golden AMI?)" aws ec2 describe-images --owners self \
  --query 'Images[].{AMI:ImageId,Nome:Name,Criada:CreationDate,Estado:State}' --output table

# ----------------------------------------------------------------------------
secao "5. IAM"
roda "Roles do projeto (nome contem tcc, qualquer caixa)" aws iam list-roles \
  --query 'Roles[?contains(RoleName,`tcc`)||contains(RoleName,`TCC`)||contains(RoleName,`Tcc`)].{Role:RoleName,Criada:CreateDate}' --output table
roda "Instance profiles" aws iam list-instance-profiles \
  --query 'InstanceProfiles[].{Perfil:InstanceProfileName,Roles:join(`,`,Roles[].RoleName)}' --output table
roda "Policies criadas na conta (customer managed)" aws iam list-policies --scope Local \
  --query 'Policies[].{Policy:PolicyName,Anexos:AttachmentCount,Criada:CreateDate}' --output table
roda "Grupos" aws iam list-groups --query 'Groups[].GroupName' --output table
printf '\n--- Usuarios: grupos e MFA\n' >> "$SAIDA"
for U in $(aws iam list-users --query 'Users[].UserName' --output text 2>/dev/null); do
  MFA=$(aws iam list-mfa-devices --user-name "$U" --query 'length(MFADevices)' --output text 2>/dev/null)
  GR=$(aws iam list-groups-for-user --user-name "$U" --query 'Groups[].GroupName' --output text 2>/dev/null | tr '\t' ',')
  POL=$(aws iam list-attached-user-policies --user-name "$U" --query 'AttachedPolicies[].PolicyName' --output text 2>/dev/null | tr '\t' ',')
  echo "  $U -> MFA: ${MFA:-?} | grupos: ${GR:-nenhum} | policies diretas: ${POL:-nenhuma}" >> "$SAIDA"
done

# ----------------------------------------------------------------------------
secao "6. OUTRAS REGIOES (recursos esquecidos)"
for R in $(aws ec2 describe-regions --query 'Regions[].RegionName' --output text 2>/dev/null); do
  [ "$R" = "us-east-1" ] && continue
  I=$(aws ec2 describe-instances --region "$R" --filters Name=instance-state-name,Values=pending,running,stopping,stopped --query 'length(Reservations[].Instances[])' --output text 2>/dev/null || echo "?")
  N=$(aws ec2 describe-nat-gateways --region "$R" --filter Name=state,Values=available,pending --query 'length(NatGateways)' --output text 2>/dev/null || echo "?")
  L=$(aws elbv2 describe-load-balancers --region "$R" --query 'length(LoadBalancers)' --output text 2>/dev/null || echo "?")
  V=$(aws ec2 describe-vpcs --region "$R" --filters Name=is-default,Values=false --query 'length(Vpcs)' --output text 2>/dev/null || echo "?")
  if [ "$I" != "0" ] || [ "$N" != "0" ] || [ "$L" != "0" ] || [ "$V" != "0" ]; then
    echo "  $R -> instancias: $I | NAT: $N | load balancers: $L | VPCs nao padrao: $V" >> "$SAIDA"
  fi
done
echo "  (fim; nenhuma regiao listada = tudo limpo)" >> "$SAIDA"

echo
echo "Pronto: $SAIDA"
echo "Baixe em Actions > Download file e envie."
