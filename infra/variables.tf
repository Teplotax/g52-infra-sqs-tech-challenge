variable "name" {
  type = string
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "environment" {
  type = string
}

variable "destroy" {
  type    = bool
  default = false
}

# quantas vezes a mensagem volta antes de ir para a dlq
variable "max_receive_count" {
  type    = number
  default = 5
}
