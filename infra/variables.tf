# =============================================================================
# variables.tf — Valores ajustáveis sem mexer no resto do código
# =============================================================================
# Cada variável tem um valor padrão. Para mudar, edite terraform.tfvars
# (não precisa mexer aqui).
# =============================================================================

variable "regiao" {
  description = "Regiao da AWS onde tudo e criado"
  type        = string
  default     = "us-east-1"
}

# ---------------------------------------------------------------- Servidores
variable "tipo_instancia" {
  description = "Tamanho das EC2. t3.micro: 2 vCPU, 1 GB de RAM, suficiente para um site estatico"
  type        = string
  default     = "t3.micro"
}

variable "ami_id" {
  description = "AMI fixa das EC2 (Amazon Linux 2023 x86_64). Trocar so por decisao do grupo"
  type        = string
  default     = "ami-0f89c34c58de6af79" # a que esta rodando desde 09/12
}

# ---------------------------------------------------------------- Alertas
variable "email_alertas" {
  description = "E-mail que recebe os alarmes. NAO colocar aqui (repositorio publico): use export TF_VAR_email_alertas=... no CloudShell"
  type        = string

  validation {
    condition     = can(regex("^[^@ ]+@[^@ ]+\\.[^@ ]+$", var.email_alertas))
    error_message = "Informe um e-mail valido em TF_VAR_email_alertas."
  }
}

# ---------------------------------------------------------------- Auto Scaling (horario comercial)
variable "asg_minimo" {
  description = "Minimo de instancias durante o dia (2 = uma em cada AZ, para resiliencia)"
  type        = number
  default     = 2
}

variable "asg_maximo" {
  description = "Maximo de instancias no pico de acessos"
  type        = number
  default     = 6
}

variable "asg_desejado" {
  description = "Quantidade inicial de instancias"
  type        = number
  default     = 2
}

variable "cpu_alvo" {
  description = "CPU media (%) que o Auto Scaling tenta manter. Acima disso, cria instancias; abaixo, remove"
  type        = number
  default     = 50
}

# ---------------------------------------------------------------- Elasticidade por horario
variable "fuso_horario" {
  description = "Fuso usado pelos agendamentos"
  type        = string
  default     = "America/Sao_Paulo"
}

variable "horario_madrugada" {
  description = "Quando encolher (formato cron: minuto hora dia mes dia-da-semana). Padrao: 00:00"
  type        = string
  default     = "0 0 * * *"
}

variable "horario_comercial" {
  description = "Quando voltar ao tamanho normal. Padrao: 07:00"
  type        = string
  default     = "0 7 * * *"
}

variable "madrugada_minimo" {
  description = "Minimo de instancias de madrugada (1 = economia; aceita perder redundancia com pouco acesso)"
  type        = number
  default     = 1
}

variable "madrugada_maximo" {
  description = "Maximo de instancias de madrugada"
  type        = number
  default     = 2
}

# ---------------------------------------------------------------- Site
variable "site_tarball_url" {
  description = "Endereco do pacote .tar.gz do repositorio do site no GitHub (branch main)"
  type        = string
  default     = "https://github.com/jonshawty/tcc-escola-tech/archive/refs/heads/main.tar.gz"
}

variable "site_pasta" {
  description = "Pasta, dentro do repositorio, onde esta o index.html. '.' = raiz do repositorio"
  type        = string
  default     = "."
}

# ---------------------------------------------------------------- Painel de Operacoes (admin.tf)
variable "admin_nome" {
  description = "Nome exibido do administrador do painel (o e-mail vem de TF_VAR_email_alertas)"
  type        = string
  default     = "Jonata"
}

variable "origem_painel" {
  description = "Origem (dominio) do painel no GitHub Pages; a API so aceita chamadas desta origem"
  type        = string
  default     = "https://jonshawty.github.io"
}

variable "estresse_max_minutos" {
  description = "Tempo maximo de um estresse de CPU disparado pelo painel"
  type        = number
  default     = 10
}
