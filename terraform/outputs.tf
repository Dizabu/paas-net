output "vpn_public_ip" {
  description = "IP publica fija del servidor VPN."
  value       = aws_eip.vpn.public_ip
}

output "ssh" {
  description = "Para entrar al servidor."
  value       = "ssh -i ../.ssh-keys/paas_ed25519 ubuntu@${aws_eip.vpn.public_ip}"
}
