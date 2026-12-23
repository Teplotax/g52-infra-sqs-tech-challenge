# g52-infra-sqs-tech-challenge

Terraform das filas **Amazon SQS** do Tech Challenge (Grupo 52), Fase 4. Todas as filas da saga e a fila de cadastro da Lambda de autenticação, cada uma com a sua DLQ, ficam neste repositório. Os serviços só recebem permissão nas filas pelo nome.

## Links

| | |
|---|---|
| Documentação da API (Swagger) | https://teplotax.github.io/doc-api-g52-tech-challenge-v1/ |
| Arquitetura da solução (diagramas, RFCs, ADRs) | [`g52-app-tech-challenge/docs/arquitetura`](https://github.com/Teplotax/g52-app-tech-challenge/tree/main/docs/arquitetura) |
| Contrato das mensagens | [`mensagens.md`](https://github.com/Teplotax/g52-app-tech-challenge/blob/main/docs/arquitetura/mensagens.md) |
| Pipelines | [GitHub Actions](https://github.com/Teplotax/g52-infra-sqs-tech-challenge/actions) |

## Arquitetura

```mermaid
flowchart LR
    os["OS Service"]
    billing["Billing Service"]
    execution["Execution Service"]
    lambda["Lambda de autenticação"]

    replies[["g52-os-saga-replies-{env}"]]
    bcmd[["g52-billing-commands-{env}"]]
    ecmd[["g52-execution-commands-{env}"]]
    auth[["g52-auth-clientes-{env}"]]

    os -- comandos --> bcmd --> billing
    os -- comandos --> ecmd --> execution
    billing -- respostas --> replies
    execution -- respostas --> replies
    replies --> os
    os -- cadastro de clientes --> auth --> lambda
```

| Fila | Consumidor | Produtores | Visibilidade |
|---|---|---|---|
| `g52-os-saga-replies-{env}` | OS Service | Billing e Execution | 30 s |
| `g52-billing-commands-{env}` | Billing Service | OS Service | 30 s |
| `g52-execution-commands-{env}` | Execution Service | OS Service | 30 s |
| `g52-auth-clientes-{env}` | Lambda de autenticação | OS Service | 60 s |

- Todas são standard, com long polling de 20 s, retenção de 4 dias e criptografia gerenciada pelo SQS.
- Cada fila tem a sua `-dlq`, com retenção de 14 dias. Depois de 5 recebimentos sem sucesso a mensagem vai para a DLQ.
- A DLQ só aceita mensagens da própria fila (`redrive_allow_policy`). O redrive manual pelo console devolve a mensagem para a fila de origem.
- A visibilidade da `auth-clientes` é 6 vezes o timeout da Lambda (10 s), como a AWS recomenda para filas lidas por Lambda.
- O acesso é por IRSA. O Terraform de cada serviço dá à role dele permissão de consumir a própria fila e de enviar para as filas de que precisa, montando o ARN pelo nome. Por isso a ordem de deploy entre este repositório e os serviços não quebra o `terraform apply` dos serviços.

## Recursos

| Recurso | Descrição |
|---|---|
| `aws_sqs_queue.fila` | As 4 filas, uma por item de `local.filas` |
| `aws_sqs_queue.dlq` | A DLQ de cada fila |
| `aws_sqs_queue_redrive_allow_policy.dlq` | Restringe cada DLQ à própria fila |

Para criar uma fila nova, basta um item em `local.filas` (`infra/locals.tf`) com o consumidor e a visibilidade.

### Variáveis (`infra/inventories/<ambiente>/terraform.tfvars`)

| Variável | Descrição |
|---|---|
| `environment` | Sufixo dos nomes das filas |
| `name` | Nome do stack. Compõe a chave do state |
| `max_receive_count` | Recebimentos antes da DLQ (5) |
| `destroy` | `true` faz o pipeline executar `terraform destroy` |

### Outputs

`filas` e `dlqs`, mapas pelo nome curto da fila com `name`, `arn` (e `url` nas filas).

## Ordem de deploy

As filas precisam existir antes de alguém enviar ou consumir mensagens:

1. **g52-infra-sqs-tech-challenge** (este)
2. **g52-os-service-tech-challenge**, **g52-billing-service-tech-challenge** e **g52-execution-service-tech-challenge**, em qualquer ordem
3. **g52-lambda-tech-challenge**, que liga a Lambda à `auth-clientes`

Um serviço que sobe antes das filas não perde nada. O outbox tenta de novo com espera dobrada até 5 minutos, e o consumidor tenta ler a fila a cada 5 segundos até ela existir.

## Execução manual

```bash
cd infra
terraform init -reconfigure \
  -backend-config="bucket=g52-terraform-state-dev-<account-id>" \
  -backend-config="key=dev/g52-sqs-tech-challenge/terraform.tfstate" \
  -backend-config="region=us-east-1"

terraform plan  -var-file=inventories/dev/terraform.tfvars
terraform apply -var-file=inventories/dev/terraform.tfvars
```

Para ver as mensagens paradas numa DLQ:

```bash
aws sqs get-queue-attributes --queue-url $(aws sqs get-queue-url --queue-name g52-os-saga-replies-dev-dlq --query QueueUrl --output text) \
  --attribute-names ApproximateNumberOfMessages
```

## Deploy (CI/CD)

```
feature/** -> develop -> release/vX.X.X -> main
```

| Workflow | Gatilho | Ação |
|---|---|---|
| `1 - [FEAT] Build & PR` | Push em `feature/**` | Abre PR automático para `develop` |
| `2 - [DEV] Build and Deploy` | Merge em `develop` | Deploy em **dev** (`terraform apply` ou `destroy`); cria a branch e o PR `release/vX.X.X` |
| `3 - [HOM] Deploy & Promote` | Merge do PR em `release/**` | Deploy em **hom** e abre o PR da release para `main` |
| `5 - [PROD] Deploy` | Merge em `main` | Deploy em **prod** |
| `Deploy manual` | Manual | Deploy ou destroy de um ambiente |
| `Deploy` (`deploy.yml`) | Chamado pelos anteriores | Deploy reutilizável, parametrizado por ambiente |

A autenticação na AWS é via OIDC com o role `github-actions-terraform-dev`.

### Ambientes

| Ambiente | Branch | `destroy` padrão | Configuração |
|---|---|---|---|
| **dev** | `develop` | `false` (fila parada não tem custo) | `infra/inventories/dev` |
| **hom** | `release/*` | `true` | `infra/inventories/hom` |
| **prod** | `main` | `true` (ligado só para demonstração) | `infra/inventories/prod` |

Cada ambiente usa o ambiente de mesmo nome no GitHub (`Settings -> Environments`), com a variável `AWS_ACCOUNT_ID`. O state do Terraform fica no bucket `g52-terraform-state-dev-<account>`, na chave `<ambiente>/g52-sqs-tech-challenge/terraform.tfstate`.

## Tecnologias

Terraform (AWS provider 6), Amazon SQS, GitHub Actions.

## Repositórios do projeto

| Repositório | Conteúdo |
|---|---|
| [g52-os-service-tech-challenge](https://github.com/Teplotax/g52-os-service-tech-challenge) | OS Service e orquestrador da saga |
| [g52-billing-service-tech-challenge](https://github.com/Teplotax/g52-billing-service-tech-challenge) | Billing Service |
| [g52-execution-service-tech-challenge](https://github.com/Teplotax/g52-execution-service-tech-challenge) | Execution Service |
| **g52-infra-sqs-tech-challenge** (este) | Filas SQS e DLQs de todos os serviços |
| [g52-infra-eks-tech-challenge](https://github.com/Teplotax/g52-infra-eks-tech-challenge) | Cluster EKS e observabilidade |
| [g52-infra-rds-tech-challenge](https://github.com/Teplotax/g52-infra-rds-tech-challenge) | Banco do OS Service |
| [g52-infra-gateway-tech-challenge](https://github.com/Teplotax/g52-infra-gateway-tech-challenge) | REST API do API Gateway |
| [g52-api-tech-challenge-v1-ext](https://github.com/Teplotax/g52-api-tech-challenge-v1-ext) | Contrato OpenAPI |
| [g52-lambda-tech-challenge](https://github.com/Teplotax/g52-lambda-tech-challenge) | Autenticação |
| [g52-app-tech-challenge](https://github.com/Teplotax/g52-app-tech-challenge) | Monolito da Fase 3 e documentação de arquitetura |
