#!/bin/bash
# Kiosque : Chromium plein écran sur l'écran télé.
# Lancé par ~/.xinitrc (startx), lui-même lancé par ~/.profile sur tty1.

# Pas de veille ni d'écran noir
xset s off
xset s noblank
xset -dpms

# Télé en portrait ? Décommenter :
# xrandr --output HDMI-1 --rotate left

# Attendre que l'application réponde (Docker démarre parfois après l'écran)
until curl -sf http://localhost/tv > /dev/null; do sleep 2; done

# Chromium en boucle : s'il plante ou se ferme, il se relance
while true; do
  chromium \
    --kiosk --noerrdialogs --disable-infobars \
    --disable-session-crashed-bubble --no-first-run \
    --password-store=basic --incognito \
    --disable-translate --lang=fr \
    --check-for-update-interval=31536000 \
    http://localhost/tv
  sleep 2
done
