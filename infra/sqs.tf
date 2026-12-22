resource "aws_sqs_queue" "dlq" {
  for_each = local.filas

  name                      = "g52-${each.key}-${var.environment}-dlq"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
  tags                      = { consumidor = each.value.consumidor }
}

resource "aws_sqs_queue" "fila" {
  for_each = local.filas

  name                       = "g52-${each.key}-${var.environment}"
  visibility_timeout_seconds = each.value.visibilidade
  message_retention_seconds  = 345600
  receive_wait_time_seconds  = 20
  sqs_managed_sse_enabled    = true
  tags                       = { consumidor = each.value.consumidor }

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq[each.key].arn
    maxReceiveCount     = var.max_receive_count
  })
}

# só a própria fila pode mandar para a dlq dela; o redrive manual devolve para a fila de origem
resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  for_each = local.filas

  queue_url = aws_sqs_queue.dlq[each.key].id
  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.fila[each.key].arn]
  })
}
