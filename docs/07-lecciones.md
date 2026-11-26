# 7. Lecciones aprendidas

Pensadas para quien curse este curso en el futuro.

1. **Mire el disco antes de empezar, y vigílelo siempre.** Máquinas virtuales, imágenes de Docker y
   Kubernetes consumen mucho más de lo que parece. Aquí el disco se llenó y las VMs se pausaron.
   `df -h /` debería ser un hábito.
2. **Los discos qcow2 solo crecen, a menos que active `discard`.** Con `discard='unmap'` en el disco y
   `fstrim` dentro de la VM, el anfitrión recupera el espacio. Actívelo al crear las VMs, no después.
3. **Verifique que KVM esté disponible** (`ls /dev/kvm`) antes de planear con máquinas virtuales. Sin él,
   QEMU emula por software y es lentísimo.
4. **Automatice todo con scripts, Terraform y Ansible desde el primer día.** Gracias a eso fue posible
   recrear VMs y repetir la instalación. Un playbook bien escrito da `changed=0` en la segunda corrida:
   úsela como prueba.
5. **Las contraseñas y llaves privadas nunca van al repositorio.** Prepare `.gitignore` antes del primer
   commit, y no pegue credenciales en capturas de pantalla ni chats.
6. **Cuando un error es críptico, lea el código de la herramienta.** Dos errores (la huella de
   `schleuder-cli` y la carrera de Traefik) se resolvieron mirando qué esperaba realmente el programa, no
   adivinando.
7. **Pruebe cada servicio como lo haría un cliente real.** Un script que envía un correo y lo lee, o que
   cifra y descifra un mensaje, encuentra fallos que un «el contenedor está arriba» no ve.
8. **Mida el éxito con una prueba que pudiera fallar.** Varias veces el primer intento parecía bien y la
   prueba mostró lo contrario (la lista que aceptaba texto plano, el servidor de correo sin la
   configuración nueva).
9. **Conozca los detalles de cada herramienta:** docker-mailserver exige recrear el contenedor para aplicar
   cambios; OpenSSL expande todo el archivo de configuración; Ubuntu 24.04 trae nginx 1.24, que no
   conoce directivas nuevas; los archivos de configuración de MySQL se leen en orden alfabético.
10. **Cuide los costos de la nube.** Una instancia y una IP pública cobran por hora. Anote en el README cómo
    destruirlo todo (`terraform destroy`) y hágalo al terminar.
11. **Pregunte al profesor temprano.** Las respuestas sobre el alcance (qué va en FreeBSD, qué exige
    sincronizar con Active Directory) cambiaron el plan. Pregunte antes de construir, no después.
12. **Elija redes que no choquen.** Antes de definir rangos de IP revise la red de la casa y las que ya
    usan libvirt y Docker.
13. **Pruebe el acceso público desde fuera.** Una prueba desde la misma máquina, con la VPN activa, no es la
    de un visitante real; use un teléfono con datos móviles.
14. **Reparta el trabajo entre los dos integrantes** y lleven la bitácora de horas desde el principio: es
    mucho más difícil reconstruirla al final.
