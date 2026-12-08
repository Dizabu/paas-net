# Atajos para la defensa. Uso (en CADA terminal nueva):   source ~/Documents/paas-net/scripts/defensa-env.sh
# Define: vm <11|12|13> '<comando>'  (11=db, 12=web, 13=k8s), la variable K para ssh y el PATH de terraform/aws.
cd "$(dirname "${BASH_SOURCE[0]}")/.." || return
export K="-i .ssh-keys/paas_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
vm() { ssh $K paas@10.10.10.$1 "${@:2}"; }
export PATH=$PATH:/snap/bin
echo "Listo en $(pwd): usa  vm 11 'comando'  (11=db, 12=web, 13=k8s)"
