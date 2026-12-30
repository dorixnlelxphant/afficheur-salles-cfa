#!/bin/bash
# =====================================================================
#  Audit du Raspberry Pi : LECTURE SEULE, ne modifie rien.
#  Usage : sudo bash audit-pi.sh
#  Résultat : ~/audit-<machine>-<date>.txt (mots de passe et clés masqués)
# =====================================================================
set -u

[ "$(id -u)" -eq 0 ] || { echo "Lancez avec sudo : sudo bash $0"; exit 1; }

UTILISATEUR="${SUDO_USER:-root}"
DOSSIER_PERSO="$(getent passwd "$UTILISATEUR" | cut -d: -f6)"
RAPPORT="$DOSSIER_PERSO/audit-$(hostname)-$(date +%Y%m%d-%H%M).txt"

# Masque tout ce qui ressemble à un secret
masquer() {
  sed -E 's/((pass(word)?|psk|secret|token|key|pwd|mdp)[^=:]*[=:][[:space:]]*).*/\1********/I'
}

section() { printf '\n\n############ %s ############\n' "$*"; }
cmd() {   # affiche la commande puis son résultat (sans s'arrêter en cas d'erreur)
  printf '\n$ %s\n' "$*"
  bash -c "$*" 2>&1 | masquer
}
fichier() {   # affiche un fichier s'il existe, secrets masqués
  for f in "$@"; do
    [ -f "$f" ] && { printf '\n--- %s ---\n' "$f"; masquer < "$f"; }
  done
}

{
echo "Audit de $(hostname) le $(date)"

section "1. Matériel et système"
cmd "cat /proc/device-tree/model; echo"
cmd "cat /etc/os-release"
cmd "uname -a"
cmd "uptime"
cmd "free -h"
cmd "df -h -x tmpfs -x devtmpfs"
cmd "vcgencmd measure_temp 2>/dev/null; vcgencmd get_throttled 2>/dev/null"

section "2. Réseau"
cmd "hostname -I"
cmd "ip -br addr"
cmd "ip route"
cmd "cat /etc/resolv.conf"
cmd "systemctl is-active NetworkManager dhcpcd systemd-networkd 2>/dev/null"
cmd "nmcli -t -f NAME,TYPE,DEVICE,AUTOCONNECT connection show 2>/dev/null"
cmd "for c in \$(nmcli -t -f NAME connection show 2>/dev/null | tr ' ' '#'); do c=\${c//#/ }; echo \"== \$c\"; nmcli -t -f ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns connection show \"\$c\"; done"
fichier /etc/dhcpcd.conf /etc/network/interfaces
cmd "ls /etc/network/interfaces.d /etc/NetworkManager/system-connections 2>/dev/null"
cmd "ping -c1 -W3 1.1.1.1 >/dev/null && echo 'Internet : OK' || echo 'Internet : NON'"

section "3. SSH"
cmd "systemctl is-active ssh; systemctl is-enabled ssh"
cmd "sshd -T 2>/dev/null | grep -Ei '^(port|listenaddress|permitrootlogin|passwordauthentication|pubkeyauthentication|allowusers|allowgroups) '"
cmd "ls -la /etc/ssh/sshd_config.d/"
cmd "for d in /root /home/*; do [ -f \$d/.ssh/authorized_keys ] && echo \"\$d : \$(wc -l < \$d/.ssh/authorized_keys) clé(s) autorisée(s)\"; done"

section "4. Utilisateurs et droits"
cmd "awk -F: '\$3>=1000 && \$3<65534 {print \$1, \"uid=\"\$3, \"home=\"\$6, \"shell=\"\$7}' /etc/passwd"
cmd "for u in \$(awk -F: '\$3>=1000 && \$3<65534 {print \$1}' /etc/passwd); do echo \"\$u : \$(id -nG \$u)\"; done"
cmd "ls -la /etc/sudoers.d/"
cmd "grep -rhv '^#' /etc/sudoers.d/ 2>/dev/null | grep -v '^\$'"
cmd "last -n 15 2>/dev/null"

section "5. Pare-feu"
cmd "ufw status verbose"
cmd "ufw status numbered"
cmd "iptables -S | head -n 80"

section "6. Fail2ban"
cmd "systemctl is-active fail2ban"
cmd "fail2ban-client status 2>/dev/null"
cmd "ls -la /etc/fail2ban/jail.d /etc/fail2ban/filter.d 2>/dev/null | head -n 80"
fichier /etc/fail2ban/jail.local /etc/fail2ban/jail.d/*.conf

section "7. Docker"
cmd "docker --version; docker compose version 2>/dev/null; docker-compose --version 2>/dev/null"
cmd "docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'"
cmd "docker images"
cmd "docker volume ls"
cmd "docker network ls"
cmd "docker system df"

section "8. Application actuelle (/opt)"
cmd "ls -la /opt"
cmd "find /opt -maxdepth 3 -not -path '*/node_modules*' -not -path '*/__pycache__*' | sort | head -n 200"
fichier /opt/afficheur/docker-compose.yml /opt/afficheur/flask-app/Dockerfile /opt/afficheur/flask-app/requirements.txt
cmd "find /opt/afficheur/nginx -name '*.conf' -exec sh -c 'echo \"--- {}\"; cat {}' \\;"
cmd "[ -f /opt/afficheur/.env ] && echo 'Variables du .env (valeurs masquées) :' && cut -d= -f1 /opt/afficheur/.env"

section "9. Écran (kiosque)"
cmd "ps -eo user,pid,cmd | grep -Ei 'chromium|startx|Xorg|kiosk' | grep -v grep | cut -c1-200"
cmd "cat /etc/systemd/system/getty@tty1.service.d/*.conf 2>/dev/null"
cmd "ls -la $DOSSIER_PERSO"
fichier "$DOSSIER_PERSO/kiosk.sh" "$DOSSIER_PERSO/.xinitrc" "$DOSSIER_PERSO/.profile" "$DOSSIER_PERSO/.bash_profile"
cmd "ls /etc/xdg/autostart $DOSSIER_PERSO/.config/autostart 2>/dev/null"
fichier /boot/firmware/config.txt /boot/config.txt
fichier /boot/firmware/cmdline.txt /boot/cmdline.txt

section "10. Services et tâches planifiées"
cmd "systemctl list-unit-files --type=service --state=enabled --no-pager"
cmd "systemctl list-units --type=service --state=running --no-pager"
cmd "systemctl --failed --no-pager"
cmd "systemctl list-timers --no-pager"
cmd "for u in root \$(awk -F: '\$3>=1000 && \$3<65534 {print \$1}' /etc/passwd); do echo \"== crontab \$u\"; crontab -l -u \$u 2>&1; done"
cmd "ls -la /etc/cron.d /etc/cron.daily 2>/dev/null"
fichier /etc/rc.local

section "11. Ports ouverts"
cmd "ss -tulnp"

section "12. Paquets installés à la main"
cmd "apt-mark showmanual"
cmd "dpkg -l | grep -Ei 'vsftpd|ftp|apache|nginx|mysql|mariadb|php|samba|vnc|xrdp|tailscale|wireguard|openvpn' "

section "13. Erreurs récentes"
cmd "journalctl -p err -b --no-pager | tail -n 40"
} > "$RAPPORT" 2>&1

chown "$UTILISATEUR": "$RAPPORT"
chmod 600 "$RAPPORT"
echo "Audit terminé : $RAPPORT"
echo "Relisez-le avant de l'envoyer (les mots de passe et clés sont normalement masqués)."
