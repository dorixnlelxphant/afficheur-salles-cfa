"""Outil en ligne de commande pour l'admin du Pi.

Créer ou changer le compte du panel :
    docker compose exec flask python manage.py motdepasse
"""
import getpass
import sys

from werkzeug.security import generate_password_hash

import db


def motdepasse():
    db.init_db()
    identifiant = input("Identifiant : ").strip()
    if not identifiant:
        sys.exit("Identifiant vide, rien n'a été changé.")
    mdp = getpass.getpass("Mot de passe (rien ne s'affiche, c'est normal) : ")
    if len(mdp) < 10:
        sys.exit("Mot de passe trop court : 10 caractères minimum. Rien n'a été changé.")
    if getpass.getpass("Retapez le mot de passe : ") != mdp:
        sys.exit("Les deux mots de passe sont différents. Rien n'a été changé.")

    con = db.connexion()
    for cle, valeur in [("admin_user", identifiant),
                        ("admin_hash", generate_password_hash(mdp))]:
        con.execute(
            "INSERT INTO reglages (cle, valeur) VALUES (?, ?) "
            "ON CONFLICT(cle) DO UPDATE SET valeur = excluded.valeur",
            (cle, valeur),
        )
    con.commit()
    con.close()
    print(f"Compte « {identifiant} » enregistré. Il est utilisable tout de suite.")


if __name__ == "__main__":
    if sys.argv[1:] == ["motdepasse"]:
        motdepasse()
    else:
        print(__doc__)
