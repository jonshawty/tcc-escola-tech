# Testes de resiliência e escalabilidade (Fase 5)

Scripts para provar, com números, os três comportamentos que o case pede: **crescer no pico**, **encolher depois** e **continuar no ar quando algo falha**. Todos rodam no CloudShell (logado com MFA), usam o **SSM** para agir nas instâncias (sem SSH) e são o **plano B** do painel `/admin/operacoes`.

> Rode depois das **07h**: entre 00h e 07h o grupo fica com 1 instância de propósito.

| Script | O que simula | O que provar |
|---|---|---|
| `status.sh` | — | Acompanhar o grupo a cada 10 s (deixe numa aba separada) |
| `estresse-cpu.sh [min]` | Pico de campanha (CPU a 100%) | O Auto Scaling cria instâncias e depois encolhe |
| `carga-http.sh [min] [paralelo]` | Muitos alunos acessando | O site responde 200 sob carga; gráfico de requisições sobe |
| `derrubar-instancia.sh [id]` | Um servidor trava | O site não cai; mede o tempo de detecção e de recuperação |
| `derrubar-az.sh <az>` | Uma AZ inteira cai | O site segue pela outra AZ; mede a recuperação |
| `restaurar.sh` | — | Encerra estresse e religa o Nginx |

## Roteiro sugerido (≈ 40 min)

```bash
cd ~/tcc-escola-tech && git pull
# Aba 1 (Actions > New tab):
bash scripts/testes/status.sh
# Aba 2:
bash scripts/testes/derrubar-instancia.sh      # ~5-8 min, anote o RTO
bash scripts/testes/estresse-cpu.sh 8          # ~20 min até encolher
bash scripts/testes/derrubar-az.sh us-east-1b  # ~5-8 min
```

Durante cada teste: grave a tela do **dashboard** `tcc-escola-tech` e do terminal. Os resumos impressos no fim (tempos e disponibilidade) vão para os slides 9, 10 e 13.
