# Escola Tech — TCC Escola da Nuvem (Grupo 2)

Case 3: hospedagem resiliente e elástica do site de matrículas da Escola Tech na AWS.

## Estrutura do repositório

```
tcc-escola-tech/
├── index.html              ← site (landing page)
├── health/                 ← /health simulado (GitHub Pages)
├── admin/operacoes/        ← Painel de Operações (login Cognito, testes reais)
├── infra/                  ← infraestrutura como código (Terraform)
│   └── README.md           ← guia passo a passo da Fase 1
├── scripts/
│   ├── bootstrap.sh        ← prepara o CloudShell (Terraform + bucket de state)
│   ├── inventario.sh       ← levanta os recursos da conta (só leitura)
│   └── verificar.sh        ← confere o site atrás do ALB
└── docs/
    └── iam/                ← policies de permissão mínima (aplicar no fim)
```

## Onde o site roda

| Ambiente | Para quê | Endereço |
|---|---|---|
| GitHub Pages | Protótipo para o grupo | https://jonshawty.github.io/tcc-escola-tech/ |
| AWS (ALB + EC2 + Auto Scaling) | Projeto do TCC | saída `url_do_site` do Terraform |

Na AWS, cada EC2 baixa este repositório ao nascer e publica só os arquivos do site (as pastas `infra`, `scripts` e `docs` são removidas). Lá, o `/health` é real e o rodapé mostra qual instância respondeu.

## Arquitetura

```
Aluno → ALB (2 AZs) → Target group (/health) → EC2 em subnets privadas (Auto Scaling 2–6)
                                                 └→ saída via NAT Gateway
```

Detalhes, decisões técnicas e passo a passo: [infra/README.md](infra/README.md).
