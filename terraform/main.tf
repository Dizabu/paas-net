# Servidor VPN en AWS: una instancia Ubuntu 24.04 con IP fija (Elastic IP).
# Terraform solo crea la infraestructura; Ansible (ansible/vpn.yml) instala OpenVPN.

# AMI oficial de Ubuntu 24.04 (Canonical), la mas reciente de la region.
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

data "aws_vpc" "default" {
  default = true
}

resource "aws_key_pair" "vpn" {
  key_name   = "paas-net-vpn"
  public_key = file(var.ssh_public_key_path)
}

resource "aws_security_group" "vpn" {
  name        = "paas-net-vpn"
  description = "OpenVPN (TCP) y SSH de administracion"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "OpenVPN sobre TCP"
    from_port   = var.vpn_port
    to_port     = var.vpn_port
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "OpenVPN TUN sobre TCP (telefono)"
    from_port   = var.vpn_tun_port
    to_port     = var.vpn_tun_port
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  # Acceso publico al CMS: nginx en este servidor (Let's Encrypt usa el 80 para validar el dominio).
  ingress {
    description = "HTTP (validacion de LetsEncrypt y redireccion a HTTPS)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS (CMS publico)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "SSH (administracion con Ansible)"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  egress {
    description = "Todo el trafico saliente (los clientes salen a Internet por aqui)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "vpn" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.vpn.key_name
  vpc_security_group_ids = [aws_security_group.vpn.id]

  # Imprescindible: el servidor reenvia paquetes de los clientes VPN hacia Internet,
  # y AWS descarta por defecto el trafico cuya IP origen no es la de la instancia.
  source_dest_check = false

  # "most_recent" cambia cada vez que Canonical publica una imagen, y una AMI distinta obliga a
  # RECREAR la instancia (se perderian nginx, el certificado y la VPN). Se ignora: el servidor ya creado
  # se conserva; la AMI solo cuenta al crear uno nuevo.
  lifecycle {
    ignore_changes = [ami]
  }

  root_block_device {
    volume_size = 8
    volume_type = "gp3"
  }

  tags = { Name = "paas-net-vpn" }
}

# IP publica fija: los perfiles .ovpn de los clientes apuntan a ella.
resource "aws_eip" "vpn" {
  domain   = "vpc"
  instance = aws_instance.vpn.id
  tags     = { Name = "paas-net-vpn" }
}

# Inventario para Ansible, generado con la IP real.
resource "local_file" "ansible_inventory" {
  filename        = "${path.module}/../ansible/inventory-vpn.ini"
  file_permission = "0644"
  content         = <<-EOT
    # Generado por Terraform: no editar a mano.
    [vpn]
    vpn-aws ansible_host=${aws_eip.vpn.public_ip}

    [vpn:vars]
    ansible_user=ubuntu
    ansible_ssh_private_key_file=../.ssh-keys/paas_ed25519
    vpn_port=${var.vpn_port}
    vpn_tun_port=${var.vpn_tun_port}
  EOT
}
