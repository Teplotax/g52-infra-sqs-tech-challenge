locals {
  project = "tech-challenge"
  squad   = "grupo-52"
  sigla   = "g52"

  common_tags = {
    environment = var.environment
    squad       = local.squad
    sigla       = local.sigla
    project     = local.project
    resource    = "sqs"
    service     = var.name
  }

  # chave = nome curto, vira g52-<chave>-<env>; consumidor só documenta quem lê (docs/arquitetura/mensagens.md)
  filas = {
    "os-saga-replies" = {
      consumidor   = "os-service"
      visibilidade = 30
    }
    "billing-commands" = {
      consumidor   = "billing-service"
      visibilidade = 30
    }
    "execution-commands" = {
      consumidor   = "execution-service"
      visibilidade = 30
    }
    # lida pela lambda de autenticação: a AWS pede visibilidade de 6x o timeout da função (10 s)
    "auth-clientes" = {
      consumidor   = "lambda-auth"
      visibilidade = 60
    }
  }
}
