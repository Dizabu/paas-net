# Terraform: servidor VPN en AWS

Crea una instancia Ubuntu 24.04 (`t3.micro`) con IP elastica, un grupo de seguridad
(TCP 1194 abierto, SSH) y escribe `ansible/inventory-vpn.ini` con la IP.

```bash
export AWS_ACCESS_KEY_ID=...        # o: aws configure
export AWS_SECRET_ACCESS_KEY=...
terraform init
terraform plan
terraform apply
cd ../ansible && ansible-playbook -i inventory-vpn.ini vpn.yml
```

**Costo:** la instancia y la IP publica se cobran por hora (centavos al dia). Una cuenta
nueva tiene capa gratuita por 12 meses. Al terminar la defensa: `terraform destroy`.
