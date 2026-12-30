#!/bin/bash
# =====================================================================
#  Afficheur ICFA : installation de la nouvelle version
#
#  Usage (depuis le dossier scripts/ du dépôt, sur le Pi) :
#     sudo ./deploiement.sh --verifier   # vérifie tout, ne change RIEN
#     sudo ./deploiement.sh              # installe
#
#  Ce script ne touche QUE /opt/afficheur et Chromium.
#  Il ne modifie ni SSH, ni UFW, ni le réseau, et ne redémarre pas le Pi.
#  En cas d'échec, il remet automatiquement l'ancienne version.
# =====================================================================
set -uo pipefail

CIBLE="/opt/afficheur"
HORODATAGE="$(date +%Y%m%d-%H%M)"
SAUVEGARDE="/opt/afficheur.ancien-$HORODATAGE"
PREPARATION="/opt/afficheur.nouveau"
PROJET="afficheur"                       # nom de projet Docker Compose
JOURNAL="/var/log/afficheur-deploiement.log"
SOURCE="$(dirname "$(readlink -f "$0")")/../afficheur"

# ---------- Affichage ----------
vert()  { printf '\033[32m%s\033[0m\n' "$*"; }
jaune() { printf '\033[33m%s\033[0m\n' "$*"; }
rouge() { printf '\033[31m%s\033[0m\n' "$*"; }
etape() { echo; printf '\033[1m== %s ==\033[0m\n' "$*"; }
stop()  { rouge "ARRÊT : $*"; rouge "Rien n'a été modifié."; exit 1; }

# ---------- Docker Compose : nouvelle (docker compose) ou ancienne (docker-compose) commande ----------
if docker compose version >/dev/null 2>&1; then
  COMPOSE=(docker compose -p "$PROJET")
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE=(docker-compose -p "$PROJET")
else
  COMPOSE=()
fi
compose() { (cd "$1" && shift && "${COMPOSE[@]}" "$@"); }   # compose <dossier> <commande…>

# Code HTTP d'une adresse locale (000 si rien ne répond)
code_http() { curl -s -o /dev/null -w '%{http_code}' --max-time 5 "http://localhost$1"; }

# Attend que la nouvelle appli réponde (jusqu'à 3 minutes)
appli_ok() {
  local tv api login
  for _ in $(seq 1 36); do
    tv=$(code_http /tv); api=$(code_http /api/tv); login=$(code_http /login)
    if [ "$tv" = 200 ] && [ "$api" = 200 ] && { [ "$login" = 200 ] || [ "$login" = 503 ]; }; then
      return 0
    fi
    sleep 5
  done
  echo "Dernières réponses : /tv=$tv  /api/tv=$api  /login=$login"
  return 1
}

# Utilisateur qui fait tourner l'écran (celui de Chromium), sinon celui qui a lancé sudo
utilisateur_kiosque() {
  local u
  u=$(ps -o user= -C chromium,chromium-browser 2>/dev/null | head -n1 | tr -d ' ')
  echo "${u:-${SUDO_USER:-root}}"
}

# =====================================================================
#  1. Vérifications : on ne change rien tant que tout n'est pas OK
# =====================================================================
verifier() {
  etape "1. Vérifications (rien n'est modifié)"
  local ok=1

  [ "$(id -u)" -eq 0 ]            && vert "✔ Lancé avec sudo"         || { rouge "✘ Lancez avec sudo"; ok=0; }
  [ -f "$SOURCE/docker-compose.yml" ] && vert "✔ Fichiers du livrable présents" || { rouge "✘ Dossier afficheur/ introuvable (lancer depuis scripts/ du dépôt)"; ok=0; }
  command -v docker >/dev/null    && vert "✔ Docker installé"         || { rouge "✘ Docker absent"; ok=0; }
  [ ${#COMPOSE[@]} -gt 0 ]        && vert "✔ Docker Compose : ${COMPOSE[*]:0:2}" || { rouge "✘ Docker Compose absent"; ok=0; }
  command -v curl >/dev/null      && vert "✔ curl installé"           || { rouge "✘ curl absent (sudo apt install curl)"; ok=0; }
  vert "✔ Architecture : $(uname -m)"

  local libre
  libre=$(df -Pm /opt | awk 'NR==2 {print $4}')
  [ "${libre:-0}" -ge 1500 ] && vert "✔ Espace disque libre : ${libre} Mo" \
                             || { rouge "✘ Pas assez de place dans /opt (${libre} Mo, il faut 1500 Mo)"; ok=0; }

  if curl -s -o /dev/null --max-time 10 https://pypi.org; then
    vert "✔ Accès Internet (nécessaire pour construire l'appli)"
  else
    rouge "✘ Pas d'accès Internet : impossible de télécharger Python et Flask"; ok=0
  fi

  if [ -d "$CIBLE" ]; then
    vert "✔ Version actuelle trouvée dans $CIBLE (elle sera sauvegardée)"
    echo "   /tv répond actuellement : $(code_http /tv)"
  else
    jaune "! Aucune version actuelle dans $CIBLE : installation neuve"
  fi
  [ -e "$PREPARATION" ] && jaune "! $PREPARATION existe déjà (reste d'un essai) : il sera remplacé"

  if [ -f "$SOURCE/data/afficheur.db" ]; then
    vert "✔ Base préparée fournie (data/afficheur.db) : elle sera utilisée"
  else
    echo "   Pas de base fournie : l'appli démarrera avec les exemples"
  fi
  echo "   Utilisateur de l'écran : $(utilisateur_kiosque)"

  [ $ok -eq 1 ] || stop "corrigez les points en rouge, puis relancez."
  vert "Tout est prêt."
}

# =====================================================================
#  Retour à l'ancienne version (appelé automatiquement en cas d'échec)
# =====================================================================
restaurer() {
  rouge "Échec : retour à l'ancienne version…"
  [ -d "$CIBLE" ] && compose "$CIBLE" down >/dev/null 2>&1
  [ -d "$CIBLE" ] && mv "$CIBLE" "/opt/afficheur.echec-$HORODATAGE"
  if [ -d "$SAUVEGARDE" ]; then
    mv "$SAUVEGARDE" "$CIBLE"
    compose "$CIBLE" up -d --build
    systemctl is-active --quiet fail2ban && systemctl restart fail2ban
    pkill -f chromium 2>/dev/null
    jaune "Ancienne version remise en place. /tv répond : $(code_http /tv)"
  fi
  rouge "La version en échec est gardée dans /opt/afficheur.echec-$HORODATAGE pour comprendre."
  rouge "Journal complet : $JOURNAL"
  exit 1
}

# =====================================================================
#  Installation
# =====================================================================
installer() {
  etape "2. Préparation de la nouvelle version (l'ancienne tourne encore)"
  rm -rf "$PREPARATION"
  cp -a "$SOURCE" "$PREPARATION"
  mkdir -p "$PREPARATION/data" "$PREPARATION/logs/nginx"
  # Construire l'appli AVANT d'arrêter l'ancienne : si ça échoue, rien n'est coupé
  compose "$PREPARATION" build  || { rm -rf "$PREPARATION"; stop "la construction de l'appli a échoué."; }
  compose "$PREPARATION" pull nginx || { rm -rf "$PREPARATION"; stop "impossible de télécharger Nginx."; }
  vert "✔ Nouvelle version construite"

  etape "3. Bascule (la télé est coupée quelques secondes)"
  if [ -d "$CIBLE" ]; then
    compose "$CIBLE" down || jaune "! L'ancienne version ne s'est pas arrêtée proprement, on continue"
    mv "$CIBLE" "$SAUVEGARDE"
    vert "✔ Ancienne version sauvegardée dans $SAUVEGARDE"
  fi
  mv "$PREPARATION" "$CIBLE"
  # Fichiers de logs attendus par Fail2ban, et droits pour l'utilisateur du conteneur (uid 1000)
  touch "$CIBLE/logs/nginx/access.log" "$CIBLE/logs/nginx/error.log"
  chown -R 1000:1000 "$CIBLE/data"
  compose "$CIBLE" up -d || restaurer

  etape "4. Contrôle de la nouvelle version"
  if appli_ok; then
    vert "✔ /tv, /api/tv et /login répondent"
  else
    compose "$CIBLE" logs --tail 30
    restaurer
  fi

  # Fail2ban lit les logs dans /opt/afficheur/logs : on le relance pour qu'il suive les nouveaux fichiers
  if systemctl is-active --quiet fail2ban; then
    systemctl restart fail2ban && vert "✔ Fail2ban relancé"
  fi

  etape "5. Compte du panel admin"
  if [ "$(code_http /login)" = 503 ]; then
    echo "Aucun compte : créez-le maintenant (10 caractères minimum)."
    for _ in 1 2 3; do
      compose "$CIBLE" exec flask python manage.py motdepasse && break
    done
  else
    echo "Un compte existe déjà (base préparée). Pour le changer plus tard :"
    echo "   cd $CIBLE && sudo docker compose exec flask python manage.py motdepasse"
  fi

  etape "6. Écran télé"
  local u
  u=$(utilisateur_kiosque)
  if pgrep -f chromium >/dev/null; then
    pkill -f chromium
    vert "✔ Chromium relancé : la télé affiche la nouvelle version d'ici quelques secondes"
  else
    jaune "! Chromium ne tourne pas : la télé est peut-être éteinte, ou le kiosque arrêté"
  fi

  # Aperçu de l'écran, pour vérifier à distance sans voir la télé
  local apercu="/home/$u/apercu-tv.png" profil
  if command -v chromium >/dev/null && id "$u" >/dev/null 2>&1; then
    profil=$(sudo -u "$u" mktemp -d)
    sudo -u "$u" chromium --headless=new --disable-gpu --hide-scrollbars \
      --window-size=1920,1080 --virtual-time-budget=6000 --user-data-dir="$profil" \
      --screenshot="$apercu" http://localhost/tv >/dev/null 2>&1
    rm -rf "$profil"
    [ -f "$apercu" ] && vert "✔ Aperçu de l'écran : $apercu (à récupérer par SCP)"
  fi

  etape "Terminé"
  vert "Nouvelle version en place."
  echo "  Écran télé : http://$(hostname -I | awk '{print $1}')/tv"
  echo "  Panel admin : http://$(hostname -I | awk '{print $1}')/admin"
  [ -d "$SAUVEGARDE" ] && echo "  Revenir à l'ancienne version : sudo ./scripts/retour-arriere.sh"
}

# =====================================================================
mkdir -p "$(dirname "$JOURNAL")"
exec > >(tee -a "$JOURNAL") 2>&1          # tout est aussi écrit dans le journal
echo "===== $(date) : $0 $* ====="

verifier
[ "${1:-}" = "--verifier" ] && exit 0
echo
read -r -p "Lancer l'installation ? (o/N) " reponse
[[ "$reponse" =~ ^[oO]$ ]] || stop "installation annulée."
installer
