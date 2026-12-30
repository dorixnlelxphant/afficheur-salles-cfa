#!/bin/bash
# =====================================================================
#  Afficheur ICFA : remettre la version sauvegardée par deploiement.sh
#  Usage : sudo ./retour-arriere.sh
# =====================================================================
set -uo pipefail

CIBLE="/opt/afficheur"
PROJET="afficheur"
HORODATAGE="$(date +%Y%m%d-%H%M)"

if docker compose version >/dev/null 2>&1; then COMPOSE=(docker compose -p "$PROJET")
else COMPOSE=(docker-compose -p "$PROJET"); fi
compose() { (cd "$1" && shift && "${COMPOSE[@]}" "$@"); }

[ "$(id -u)" -eq 0 ] || { echo "Lancez avec sudo."; exit 1; }

# La sauvegarde la plus récente
SAUVEGARDE=$(ls -d /opt/afficheur.ancien-* 2>/dev/null | sort | tail -n1)
[ -n "$SAUVEGARDE" ] || { echo "Aucune sauvegarde /opt/afficheur.ancien-* trouvée."; exit 1; }

echo "Version actuelle : $CIBLE"
echo "Version remise   : $SAUVEGARDE"
read -r -p "Confirmer le retour en arrière ? (o/N) " reponse
[[ "$reponse" =~ ^[oO]$ ]] || { echo "Annulé, rien n'a changé."; exit 0; }

compose "$CIBLE" down
mv "$CIBLE" "/opt/afficheur.retire-$HORODATAGE"
mv "$SAUVEGARDE" "$CIBLE"
compose "$CIBLE" up -d --build
systemctl is-active --quiet fail2ban && systemctl restart fail2ban
pkill -f chromium 2>/dev/null

sleep 5
echo "Retour effectué. /tv répond : $(curl -s -o /dev/null -w '%{http_code}' http://localhost/tv)"
echo "La version retirée est gardée dans /opt/afficheur.retire-$HORODATAGE"
