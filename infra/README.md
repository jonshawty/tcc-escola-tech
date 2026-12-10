# Fase 1 — Infraestrutura como código (Terraform)

TCC Escola da Nuvem · Grupo 2 · Case 3: site da Escola Tech.

Esta pasta descreve toda a arquitetura do case em código. A rede e os Security Groups que já existiam (criados no console) são **importados**, sem serem recriados. O resto (role, Load Balancer, Launch Template, Auto Scaling) é **criado** pelo Terraform.

---

## 1. O que é o Terraform, em 4 ideias

1. **Código descreve a infraestrutura.** Em vez de clicar no console, escrevemos em arquivos `.tf` como a infraestrutura deve ser.
2. **`plan` mostra antes, `apply` faz.** O `terraform plan` compara o código com o que existe na AWS e lista o que vai criar, mudar ou apagar. Nada é alterado no `plan`. Só o `apply` executa, e ele pede confirmação (`yes`).
3. **State é a memória.** O Terraform guarda num arquivo (o *state*) quais recursos da AWS correspondem a quais blocos do código. Ele fica num bucket S3, criptografado e versionado.
4. **Import adota o que já existe.** Um bloco `import` diz: "este recurso do código é aquele que já está na AWS, com este ID". O Terraform passa a gerenciá-lo sem recriar.

---

## 2. Onde está cada coisa

```
tcc-escola-tech/                  (repositório)
├── scripts/
│   ├── bootstrap.sh         ← prepara o CloudShell (rodar uma vez)
│   ├── inventario.sh        ← levantamento da conta (Fase 0)
│   └── verificar.sh         ← confere se o site está no ar atrás do ALB
└── infra/
    ├── README.md            ← este guia
    ├── versions.tf          ← versões e onde fica o state (S3)
    ├── provider.tf          ← conexão com a AWS, conta permitida, tags padrão
    ├── variables.tf         ← valores ajustáveis (tamanho, CPU alvo, horários)
    ├── terraform.tfvars     ← onde o grupo muda esses valores
    ├── network.tf           ← VPC, subnets, IGW, NAT, rotas       (importados)
    ├── security.tf          ← Security Groups do ALB e das EC2    (importados)
    ├── imports.tf           ← IDs dos recursos importados
    ├── iam.tf               ← role das EC2 (acesso via SSM)        (novo)
    ├── compute.tf           ← Launch Template ("receita" do servidor) (novo)
    ├── user-data.sh.tftpl   ← script que cada EC2 roda ao nascer
    ├── alb.tf               ← Load Balancer, target group, /health  (novo)
    ├── asg.tf               ← Auto Scaling, CPU alvo, horários      (novo)
    └── outputs.tf           ← URL do site e nomes úteis
```

Cada arquivo começa com um comentário explicando o que faz e por quê.

### Arquitetura resultante

```
Aluno ──HTTP──> ALB (subnets públicas 1a e 1b, tcc-sg-alb)
                 │  health check: GET /health a cada 15 s
                 ▼
          Target group tcc-tg-web
                 │
     ┌───────────┴───────────┐
  EC2 (privada 1a)       EC2 (privada 1b)      ← Auto Scaling tcc-asg-web
  tcc-sg-ec2              tcc-sg-ec2             mín. 2 · máx. 6 · CPU alvo 50%
     │                       │                   madrugada: 1 · manhã: 2
     └──── saída via NAT Gateway ──> GitHub (baixa o site), repositórios, SSM
```

---

## 3. Passo a passo (no CloudShell, região N. Virginia)

> Faça login no console **com MFA** e confira a região **us-east-1** antes de começar. O CloudShell herda o MFA da sessão; por isso rodamos o Terraform lá, e não com access key.

### Passo 1 — Baixar o repositório no CloudShell

```bash
git clone https://github.com/jonshawty/tcc-escola-tech.git ~/tcc-escola-tech
cd ~/tcc-escola-tech
```

Quando o código mudar no GitHub, atualize com `git pull` dentro dessa pasta.

### Passo 2 — Preparar o ambiente (uma vez só)

```bash
bash scripts/bootstrap.sh
source ~/.bashrc
terraform version
```

**O que acontece:** confere a conta, instala o Terraform em `~/bin`, configura os plugins para ficarem em `/tmp` e cria o bucket `tcc-tfstate-021453293573` (versionado, criptografado, sem acesso público).

**Esperado:** a última linha mostra `Terraform v1.x.x`.

> O CloudShell apaga o `/tmp` quando a sessão fecha. Em toda sessão nova, rode `terraform init` de novo antes do `plan` (leva cerca de 1 minuto). O state não se perde: ele está no S3.

### Passo 3 — Inicializar

```bash
cd ~/tcc-escola-tech/infra
terraform init
terraform fmt -check
terraform validate
```

- `init`: baixa o provider da AWS e conecta ao bucket do state.
- `fmt -check`: confere a formatação. Se listar algum arquivo, rode `terraform fmt` para corrigir.
- `validate`: confere a sintaxe e as referências. **Esperado:** `Success! The configuration is valid.`

### Passo 4 — Plan (nada é alterado aqui)

```bash
terraform plan -out=fase1.tfplan
```

Leia com calma. A última linha deve ser parecida com:

```
Plan: 17 to import, 11 to add, N to change, 0 to destroy.
```

| Número | O que é | Esperado |
|---|---|---|
| **17 to import** | VPC, IGW, 4 subnets, Elastic IP, NAT, 3 route tables, 4 associações, 2 SGs | Exatamente 17 |
| **11 to add** | role, anexo da policy SSM, instance profile, Launch Template, ALB, target group, listener, ASG, política de CPU, 2 agendamentos | Exatamente 11 |
| **N to change** | Ajustes pequenos nos importados: principalmente **tags** novas (`Projeto`, `Ambiente`…) e as **descrições** das regras do SG do ALB | Só tags e descrições |
| **0 to destroy** | Nada apagado | **Tem que ser 0** |

**Regras de segurança antes de aplicar:**

- ✅ `~ update in-place` mostrando só `tags`, `tags_all` ou `description` de regras: pode seguir.
- ⛔ Qualquer `destroy`, `must be replaced` ou `-/+`: **pare e me mande a saída**. Significa que algum valor no código ficou diferente do que existe (por exemplo, um CIDR ou o nome de um SG), e aplicar recriaria o recurso.
- ⛔ `Error:` no plan: me mande a mensagem.

> Por que o SG aparece com "update"? As regras do SG do ALB ganham descrições (`HTTP da internet para o ALB`). Para isso a AWS remove e recria a regra em instantes. Como ainda não existe nenhuma instância atrás do ALB, não afeta nada.

### Passo 5 — Apply

```bash
terraform apply fase1.tfplan
```

Aplicar um arquivo de plan salvo executa **exatamente** o que você revisou no passo 4 (não pergunta de novo). Leva de 3 a 5 minutos, sendo o ALB a parte mais demorada.

**Esperado no fim:**

```
Apply complete! Resources: 17 imported, 11 added, N changed, 0 destroyed.

Outputs:
url_do_site    = "http://tcc-alb-XXXXXXXX.us-east-1.elb.amazonaws.com"
url_do_health  = "http://tcc-alb-XXXXXXXX.us-east-1.elb.amazonaws.com/health"
...
```

### Passo 6 — Verificar

Espere de **3 a 5 minutos** depois do apply: as instâncias precisam nascer, instalar o Nginx, baixar o site e passar 2 health checks seguidos.

```bash
bash ../scripts/verificar.sh
```

**Esperado:**

- 2 instâncias com estado `healthy`;
- as respostas do `/health` alternando entre **instâncias e AZs diferentes**, por exemplo:
  ```json
  {"status":"ok","servico":"escola-tech-web","instancia":"i-0abc...","zona_disponibilidade":"us-east-1a",...}
  {"status":"ok","servico":"escola-tech-web","instancia":"i-0def...","zona_disponibilidade":"us-east-1b",...}
  ```
- no navegador, o rodapé do site mostra `Servido por i-... (us-east-1a)` e muda ao recarregar.

**Isso já é a primeira evidência para o slide 14:** o ALB distribuindo entre duas AZs.

---

## 4. Se algo der errado

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `AccessDenied` / `explicit deny` em tudo | Sessão sem MFA (policy TCC-ExigirMFA) | Sair, entrar no console com MFA, abrir o CloudShell de novo |
| `terraform: command not found` | Terminal antigo | `source ~/.bashrc` |
| `Error: Backend initialization required` | Sessão nova do CloudShell (o `/tmp` foi limpo) | `terraform init` |
| Plan com `must be replaced` | Valor no código diferente do existente | Não aplicar; mandar a saída do plan |
| Instâncias `unhealthy` por mais de 5 min | User data falhou (site não baixou, Nginx não subiu) | Abrir a instância pelo **Session Manager** e rodar `sudo cat /var/log/tcc-user-data.log`; mandar o final do log |
| `Error acquiring the state lock` | Outro apply rodando (ou um que foi interrompido) | Esperar. Se ninguém mais estiver rodando: `terraform force-unlock <ID>` |

**Acessar uma instância (sem SSH):** EC2 → Instâncias → selecionar → **Conectar → Session Manager → Conectar**.

---

## 5. Comandos do dia a dia

```bash
terraform plan                     # ver o que mudaria
terraform apply                    # aplicar (pede "yes")
terraform output                   # ver URL e nomes
terraform state list               # listar o que o Terraform gerencia
terraform destroy                  # APAGAR TUDO (ver seção 6)
```

## 6. Desligar no fim do projeto (dia 15)

```bash
cd ~/tcc-escola-tech/infra
terraform init        # se for uma sessão nova
terraform destroy
```

Apaga tudo o que está no state, inclusive a rede, o NAT e o Elastic IP, que são os itens que cobram por hora. O **bucket do state não é apagado** (ele não está no Terraform, de propósito). Se quiser zerar tudo, apague depois pelo console: esvaziar o bucket (todas as versões) e excluir.

---

## 7. Decisões técnicas (base para o slide 7)

| Decisão | Por quê | Alternativa descartada |
|---|---|---|
| Terraform | Importa o que já existia, `plan` legível, muito pedido no mercado | CloudFormation: só AWS e importação mais trabalhosa |
| EC2 em subnets privadas + NAT | Servidores sem IP público; só o ALB é exposto | EC2 em subnet pública: mais barato, menos isolado |
| Um único NAT | Custo (créditos do TCC) | Um NAT por AZ: o correto em produção, o dobro do custo |
| Origem do SG das EC2 = SG do ALB | Só o ALB fala com os servidores, mesmo que o IP dele mude | Liberar por faixa de IP: frágil e menos seguro |
| Health check do ALB (`/health`) + `health_check_type = "ELB"` | O ASG substitui servidores cujo site parou, não só os que travaram | Health check de EC2: não percebe o Nginx caído |
| Target tracking de CPU em 50% | Escala sozinho, sem precisar ajustar alarmes à mão | Step scaling: mais configuração |
| Agendamento madrugada/manhã | Pedido explícito do case (elasticidade) | Só CPU: não encolhe de forma previsível |
| IMDSv2 obrigatório | Protege as credenciais da role contra SSRF | IMDSv1: vulnerável |
| Session Manager em vez de SSH | Nenhuma porta de administração aberta, acesso auditado | SSH com key pair: porta 22 exposta e chave para guardar |
| State no S3 com versionamento e lock | Ninguém perde o state, e dois applies simultâneos são bloqueados | State local: some se o CloudShell for limpo |

---

## 8. Fase 4 — Observabilidade (dashboard, alarmes e e-mail)

Arquivo novo: `monitoring.tf`. Também nesta etapa, a AMI das EC2 passou a ser **fixa** (`var.ami_id`), para que uma imagem nova publicada pela AWS não troque as instâncias sem decisão do grupo.

| Recurso | Nome | Para quê |
|---|---|---|
| Tópico SNS + inscrição | `tcc-alertas` | Manda os alarmes por e-mail |
| Alarme | `tcc-instancia-doente` | Alguma EC2 falhou no `/health` por 2 min |
| Alarme | `tcc-site-fora-do-ar` | Nenhuma EC2 saudável (crítico) |
| Alarme | `tcc-erros-5xx` | 10+ erros 5xx do ALB em 5 min |
| Alarme | `tcc-cpu-alta` | CPU média > 80% por 5 min (aviso de pico) |
| Dashboard | `tcc-escola-tech` | CPU, instâncias, saúde, requisições, latência, erros e alarmes |

Os alarmes **só avisam**. Quem escala o grupo continua sendo a política de CPU (alvo 50%). Não há alarme de "menos de 2 saudáveis" porque de madrugada o grupo fica com 1 instância de propósito.

### Como aplicar

O e-mail **não vai para o repositório** (ele é público). Defina-o no CloudShell:

```bash
echo 'export TF_VAR_email_alertas="SEU-EMAIL@exemplo.com"' >> ~/.bashrc
source ~/.bashrc

cd ~/tcc-escola-tech && git pull
cd infra
terraform init
terraform plan -out=fase4.tfplan
```

Plano esperado: **`7 to add, 0 to change, 0 to destroy`** (tópico, inscrição, 4 alarmes, dashboard). Se aparecer mudança no Launch Template ou no ASG, **pare**: a AMI fixa não bateu.

```bash
terraform apply fase4.tfplan
terraform output dashboard_url
```

Depois: abra o e-mail **"AWS Notification - Subscription Confirmation"** e clique em **Confirm subscription**. Sem isso os alertas não chegam.

### Testar o e-mail sem derrubar nada

```bash
aws cloudwatch set-alarm-state --alarm-name tcc-cpu-alta \
  --state-value ALARM --state-reason "Teste do aviso por e-mail"
```

Em até 1 minuto chega o e-mail de alarme; no minuto seguinte o CloudWatch reavalia a métrica real e manda o "OK".

---

## 9. Painel de Operações — backend (`admin.tf`)

Backend serverless que permite disparar os testes de resiliência por um painel web autenticado, sem dar nenhuma permissão extra aos servidores do site.

```
Painel (GitHub Pages) ─login─► Cognito ─token─► API Gateway (valida JWT) ─► Lambda tcc-admin
                                                                             ├─ lê ASG, ALB, CloudWatch
                                                                             └─ SSM nas EC2 tcc-web
```

| Recurso | Nome | Papel |
|---|---|---|
| User pool Cognito (plano Essentials) | `tcc-painel-operacoes` | Login por e-mail, cadastro com confirmação por código, MFA por app autenticador |
| Grupos | `admins`, `operadores` | Sem grupo = pendente (não executa nada) |
| Usuário administrador | e-mail de `TF_VAR_email_alertas` | Criado já no grupo `admins`; recebe senha temporária por e-mail |
| Lambda | `tcc-admin` (Python 3.13) | Estado ao vivo, testes e aprovação de cadastros |
| Role da Lambda | `tcc-admin-lambda-role` | Só `AWS-RunShellScript` em instâncias com `Name=tcc-web`; Cognito só neste pool |
| API Gateway (HTTP) | `tcc-admin-api` | Autorizador JWT do Cognito; CORS só para `https://jonshawty.github.io`; 10 req/s |
| Log group | `/aws/lambda/tcc-admin` | Auditoria (quem fez o quê), 7 dias |

### Rotas e quem pode chamar

| Rota | Pendente | Operador | Admin |
|---|---|---|---|
| `GET /eu` | ✅ | ✅ | ✅ |
| `GET /estado` | ❌ | ✅ | ✅ |
| `POST /acoes/estresse` · `derrubar-instancia` · `derrubar-az` · `restaurar` | ❌ | ✅ | ✅ |
| `GET /admin/cadastros` · `POST /admin/aprovar` · `POST /admin/recusar` | ❌ | ❌ | ✅ com MFA ativo |

Travas: o estresse tem no máximo 10 minutos; "derrubar instância/AZ" é recusado se o site ficaria sem nenhuma instância saudável; o admin não pode recusar a si mesmo nem outro admin.

### Como aplicar

```bash
cd ~/tcc-escola-tech && git pull
cd infra
terraform init -upgrade      # baixa o provider "archive" (novo)
terraform plan -out=painel.tfplan
```

Plano esperado: **`24 to add, 0 to change, 0 to destroy`** (15 recursos + 9 rotas da API). Qualquer mudança em Launch Template, ASG ou rede: **pare**.

```bash
terraform apply painel.tfplan
terraform output -raw painel_config_js
```

1. Copie a saída do último comando para `admin/operacoes/config.js` no repositório (etapa C) e faça o commit.
2. O `terraform init -upgrade` atualiza o `.terraform.lock.hcl` (entra o provider `archive`): versione o lock de novo, com o ponto no nome.
3. O administrador recebe por e-mail a **senha temporária** do painel.
