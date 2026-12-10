# Escola Tech — TCC Escola da Nuvem (Grupo 2)

**Case 3 — Hospedagem de site institucional resiliente e elástica na AWS.**

A Escola Tech tinha uma página de matrículas num servidor local que travava sempre que muitos alunos acessavam ao mesmo tempo, principalmente durante campanhas em redes sociais. Este projeto leva o site para a AWS com três garantias: **não cai** (2 Availability Zones e substituição automática de servidores), **cresce sozinho nos picos** (Auto Scaling por CPU) e **fica barato quando o acesso é baixo** (encolhe de madrugada).

Toda a infraestrutura está descrita em **Terraform** neste repositório e pode ser recriada com um comando.

| | Endereço |
|---|---|
| Site (AWS, atrás do ALB) | http://tcc-alb-1340935515.us-east-1.elb.amazonaws.com |
| Health check | http://tcc-alb-1340935515.us-east-1.elb.amazonaws.com/health |
| Painel de Operações | https://jonshawty.github.io/tcc-escola-tech/admin/operacoes/ |
| Protótipo (GitHub Pages) | https://jonshawty.github.io/tcc-escola-tech/ |
| Dashboard (requer login na AWS) | CloudWatch → Dashboards → `tcc-escola-tech` |

> Ambiente acadêmico, região **us-east-1**, no ar até **15/12/2026** (fim dos créditos), quando será removido com `terraform destroy`.

---

## Arquitetura

```
                              Internet
                                 │
          ┌──────────────────────┼─────────────────────────────┐
          │ VPC tcc-vpc 10.0.0.0/16                            │
          │                      ▼                             │
          │   ┌──────── ALB tcc-alb (público, Shield Standard) ┐
          │   │ subnet pública 1a       subnet pública 1b      │
          │   │ (NAT Gateway)                                  │
          │   └──────────────┬──────────────────────┬──────────┘
          │      Target group tcc-tg-web · health check GET /health (15 s)
          │                  ▼                      ▼          │
          │   ┌─── Auto Scaling tcc-asg-web (mín. 2, máx. 6) ──┐
          │   │ EC2 t3.micro (privada 1a)  EC2 t3.micro (privada 1b)
          │   │ Nginx · SSM · IMDSv2 · disco criptografado     │
          │   └────────────────────────────────────────────────┘
          │        saída via NAT: download do site, pacotes, SSM
          └────────────────────────────────────────────────────┘

Painel (GitHub Pages) → Cognito (login) → API Gateway (JWT) → Lambda tcc-admin → SSM nas EC2
CloudWatch: dashboard + 4 alarmes → SNS → e-mail
```

### Serviços AWS utilizados

| Serviço | Papel no projeto |
|---|---|
| **VPC** (2 subnets públicas, 2 privadas, IGW, NAT) | Rede isolada em 2 Availability Zones |
| **Application Load Balancer** | Única porta pública; distribui os acessos e tira do ar servidores com falha |
| **EC2 + Launch Template** | Servidores Nginx que se configuram sozinhos (user data) |
| **Auto Scaling** | Mantém 2–6 instâncias: escala por CPU (alvo 50%) e por horário (00h → 1, 07h → 2) |
| **Security Groups** | ALB aceita 80/443 da internet; EC2 aceitam **só** o ALB |
| **IAM** (roles, MFA obrigatório) | Permissões mínimas; servidores sem chaves; acesso humano só com MFA |
| **Systems Manager (SSM)** | Acesso e comandos nos servidores sem SSH (porta 22 fechada) |
| **CloudWatch + SNS** | Dashboard, alarmes e avisos por e-mail |
| **Cognito + API Gateway + Lambda** | Painel de Operações autenticado e serverless |
| **S3** | State do Terraform (versionado, criptografado, com trava) |
| **AWS Budgets** | Alerta de custo (US$ 30/mês) |
| **Shield Standard** | Proteção DDoS (camadas 3/4) automática no ALB, sem custo |

---

## Requisitos do case e como foram atendidos

| Requisito | Como foi atendido |
|---|---|
| Não cair (resiliência) | Multi-AZ; health check `/health` no ALB; Auto Scaling com `health_check_type = ELB` substitui servidores com falha |
| Suportar picos automaticamente | Target tracking de CPU em 50%, até 6 instâncias |
| Custo baixo com pouco acesso (elasticidade) | Ações agendadas: 1 instância das 00h às 07h; t3.micro; AMI e tamanhos econômicos |
| Load Balancer distribuindo o tráfego | ALB `tcc-alb` nas 2 AZs |
| EC2 protegidas | Subnets privadas, sem IP público; SG aceita só o SG do ALB |
| Servidor doente sai do tráfego | Health check a cada 15 s; 2 falhas = removido; substituto em minutos |

---

## Estrutura do repositório

```
tcc-escola-tech/
├── index.html                ← site da Escola Tech (landing page)
├── health/                   ← /health simulado (no GitHub Pages; na AWS é real)
├── admin/operacoes/          ← Painel de Operações (Cognito + API)
│   └── config.js             ← endereços gerados pelo Terraform (nada secreto)
├── infra/                    ← Terraform
│   ├── README.md             ← guia passo a passo e decisões técnicas
│   ├── network.tf · security.tf · imports.tf   ← rede e SGs (importados)
│   ├── iam.tf · compute.tf · user-data.sh.tftpl ← role, Launch Template, bootstrap
│   ├── alb.tf · asg.tf       ← Load Balancer e Auto Scaling
│   ├── monitoring.tf         ← dashboard, alarmes, SNS
│   ├── admin.tf · lambda/admin/app.py           ← backend do painel
│   └── variables.tf · outputs.tf · versions.tf · provider.tf · .terraform.lock.hcl
├── scripts/
│   ├── bootstrap.sh          ← prepara o CloudShell (Terraform + bucket de state)
│   ├── inventario.sh         ← inventário da conta (só leitura)
│   ├── validar.sh            ← compara AWS × Terraform (só leitura)
│   ├── verificar.sh          ← confere o site atrás do ALB
│   ├── evidencias.sh         ← gera o arquivo de evidências
│   └── testes/               ← testes de resiliência (plano B do painel)
└── docs/iam/                 ← policies de permissão mínima (fase final)
```

Na AWS, cada EC2 baixa este repositório ao nascer e publica só as páginas: `infra/`, `scripts/`, `docs/`, `README.md` e `.gitignore` são removidos do servidor.

---

## Como usar

Tudo roda no **AWS CloudShell** (região us-east-1), logado no console **com MFA**.

### Subir ou atualizar a infraestrutura

```bash
git clone https://github.com/jonshawty/tcc-escola-tech.git ~/tcc-escola-tech
cd ~/tcc-escola-tech
bash scripts/bootstrap.sh && source ~/.bashrc            # 1ª vez: Terraform + bucket de state
echo 'export TF_VAR_email_alertas="SEU-EMAIL"' >> ~/.bashrc && source ~/.bashrc

cd infra
terraform init
terraform plan -out=plano.tfplan                          # revisar: nunca aplicar com "destroy" inesperado
terraform apply plano.tfplan
```

Passo a passo detalhado, saídas esperadas e solução de problemas: **[infra/README.md](infra/README.md)**.

### Painel de Operações

1. Acesse https://jonshawty.github.io/tcc-escola-tech/admin/operacoes/ e clique em **Criar conta**.
2. Confirme o e-mail com o código recebido.
3. Aguarde a **aprovação do administrador** (aba Cadastros; o admin precisa de MFA ativo).
4. Aprovado, a aba **Operações** mostra o estado real da AWS e libera os testes.

| Perfil | Pode |
|---|---|
| Pendente | Só ver "aguardando aprovação" |
| Operador | Ver o estado ao vivo; estressar CPU; derrubar instância ou AZ; restaurar |
| Administrador | Tudo acima + aprovar, recusar e remover usuários |

### Testes de resiliência pelo terminal (plano B)

```bash
bash scripts/testes/status.sh                 # aba 1: acompanha o grupo a cada 10 s
bash scripts/testes/derrubar-instancia.sh     # aba 2: mede detecção e recuperação (RTO)
bash scripts/testes/estresse-cpu.sh 8         # pico de CPU → Auto Scaling cresce e depois encolhe
bash scripts/testes/derrubar-az.sh us-east-1b # queda de uma zona inteira
bash scripts/testes/restaurar.sh              # encerra qualquer teste
```

Rodar **depois das 07h** (de madrugada o grupo fica com 1 instância de propósito). Detalhes: [scripts/testes/README.md](scripts/testes/README.md).

---

## Segurança

- **Rede:** só o ALB é público; EC2 em subnets privadas, sem IP público; SG das EC2 aceita apenas o SG do ALB.
- **Acesso aos servidores:** Session Manager (SSM); nenhuma porta de administração aberta; acesso auditado.
- **Identidade:** MFA obrigatório para todos os usuários IAM (policy `TCC-ExigirMFA`); EC2 usam role (`tcc-ec2-role`), sem chaves.
- **Servidores:** IMDSv2 obrigatório (protege as credenciais da role); disco EBS criptografado.
- **Painel:** login Cognito, aprovação manual, MFA do administrador, autorização por grupo verificada no servidor, CORS restrito ao GitHub Pages, limite de 10 req/s, Lambda limitada às instâncias `tcc-web`, estresse com tempo máximo, auditoria no CloudWatch Logs.
- **DDoS:** Shield Standard automático no ALB.
- **Código:** nenhum segredo no repositório (`.gitignore` bloqueia state, plans, credenciais e saídas de scripts); e-mails entram por variável de ambiente.

**Evolução proposta:** HTTPS com domínio próprio + ACM; AWS WAF no ALB (SQL injection, XSS e limite por IP) quando as matrículas forem gravadas num banco de dados; um NAT Gateway por AZ.

---

## Custos

Estimativa com o ambiente no ar: **cerca de US$ 2,50 a 3 por dia**, dentro do budget de US$ 30/mês com alertas em 50%, 80% e previsão.

| Item | Peso |
|---|---|
| NAT Gateway | ~40% (maior custo fixo; cobrado por hora mesmo parado) |
| Application Load Balancer | ~20–25% |
| 2 × EC2 t3.micro (1 de madrugada) | ~15% |
| IPs públicos, discos, CloudWatch, Cognito, Lambda, API | restante (Cognito, Lambda e API ficam na faixa gratuita) |

Otimizações aplicadas: instâncias pequenas, encolhimento de madrugada, teto de 6 instâncias, AMI fixa (sem trocas inesperadas), `terraform destroy` ao fim do projeto.

---

## Recuperação

Os servidores não guardam dados (stateless) e toda a infraestrutura está em código.

| Cenário | Reação | Recuperação |
|---|---|---|
| Uma instância falha | ALB tira do tráfego; ASG substitui | Site não cai; tempo medido nos testes da Fase 5 |
| Uma AZ falha | Outra AZ segue atendendo; ASG lança na AZ saudável | Site não cai (limitação: NAT único na 1a) |
| Ambiente apagado | `terraform apply` a partir deste repositório | Minutos (medido em ensaio) |
| Região indisponível | `terraform apply` em outra região mudando `var.regiao` | Minutos + ajuste de rede |

RPO: zero para o site (código no Git; nenhum dado nos servidores).

---

## Histórico do projeto

| Data | Marco |
|---|---|
| 09/12 | Inventário da conta; correção do Security Group das EC2; Terraform importando a rede e criando ALB e Auto Scaling; site no ar em 2 AZs |
| 10/12 00h–07h | Primeiro ciclo automático de elasticidade (encolheu para 1, voltou para 2) |
| 10/12 | Dashboard e alarmes; AMI fixa; validação AWS × Terraform; scripts de teste; Painel de Operações (Cognito, API Gateway, Lambda) |
| 11/12 | Testes de carga e falha, medição de RTO, gravação da demo |
| 15/12 | `terraform destroy` |

---

## Equipe

Grupo 2 — Escola da Nuvem: Edcarlos, Hélio Júnior, Jonata, Lincoln, Murilo e Roberto.
