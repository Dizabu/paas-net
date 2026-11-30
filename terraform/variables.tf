variable "region" {
  description = "Region de AWS donde se crea el servidor VPN."
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "Tipo de instancia. t3.micro alcanza para una VPN de uso personal."
  type        = string
  default     = "t3.micro"
}

variable "ssh_public_key_path" {
  description = "Llave publica SSH que se instala en el servidor (la del proyecto)."
  type        = string
  default     = "../.ssh-keys/paas_ed25519.pub"
}

variable "admin_cidr" {
  description = "Desde donde se permite SSH. 0.0.0.0/0 = cualquiera (solo entra quien tenga la llave); lo ideal es tu IP: \"x.x.x.x/32\"."
  type        = string
  default     = "0.0.0.0/0"
}

variable "vpn_port" {
  description = "Puerto TCP de OpenVPN."
  type        = number
  default     = 1194
}

variable "vpn_tun_port" {
  description = "Puerto TCP del segundo servidor OpenVPN, con interfaz TUN (los telefonos no soportan TAP)."
  type        = number
  default     = 1195
}
