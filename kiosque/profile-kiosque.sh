# À ajouter à la fin de ~/.profile de l'utilisateur de l'écran.
# Kiosque uniquement sur l'écran physique (tty1), jamais en SSH.
# Pour le désactiver sans rien casser : touch ~/pas-de-kiosque
if [ -z "$DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ] && [ ! -f ~/pas-de-kiosque ]; then
  exec startx -- -nocursor
fi
