output "filas" {
  value = { for k, f in aws_sqs_queue.fila : k => { name = f.name, arn = f.arn, url = f.url } }
}

output "dlqs" {
  value = { for k, f in aws_sqs_queue.dlq : k => { name = f.name, arn = f.arn } }
}
