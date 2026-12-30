"""Base de données SQLite de l'afficheur : création, données d'exemple, lecture."""
import os
import random
import secrets
import sqlite3

from flask import g

from mots_defaut import MOTS

# Le fichier de la base, dans le dossier monté depuis la VM (./data)
DB_PATH = os.environ.get("DB_PATH", "/app/data/afficheur.db")

# Les statuts possibles quand une classe n'a pas de salle
STATUTS = {
    "entreprise": "En entreprise",
    "distanciel": "Distanciel",
    "pascours": "Pas cours",
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS classes (
    id     INTEGER PRIMARY KEY,
    nom    TEXT NOT NULL UNIQUE,
    ordre  INTEGER NOT NULL DEFAULT 0,
    matin  TEXT,          -- 'salle:<id>', 'statut:<code>' ou vide
    aprem  TEXT
);
CREATE TABLE IF NOT EXISTS salles (
    id   INTEGER PRIMARY KEY,
    nom  TEXT NOT NULL UNIQUE
);
CREATE TABLE IF NOT EXISTS mots (
    id     INTEGER PRIMARY KEY,
    texte  TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS reglages (
    cle     TEXT PRIMARY KEY,
    valeur  TEXT
);
"""

# Données d'exemple, modifiables ensuite dans l'admin
SALLES_EXEMPLE = ["Amphi", "Labo réseau", "Salle 101", "Salle 102",
                  "Salle 105", "Salle 106", "Salle 203", "Salle 204"]
CLASSES_EXEMPLE = [
    ("SIO 1", "Salle 204", "Salle 204"),
    ("SIO 2", "Labo réseau", "Salle 102"),
    ("CJN 1", "Salle 101", "Salle 101"),
    ("CJN 2", "statut:entreprise", "statut:entreprise"),
    ("MCO 1", "Salle 203", "statut:distanciel"),
    ("MCO 2", "Salle 105", "Salle 203"),
    ("NDRC 1", "Amphi", "statut:pascours"),
    ("GPME 2", "Salle 106", "Salle 106"),
]


def connexion():
    """Ouvre une connexion SQLite où chaque ligne se lit comme un dictionnaire."""
    con = sqlite3.connect(DB_PATH, timeout=10)
    con.row_factory = sqlite3.Row
    return con


def get_db():
    """Une seule connexion par requête web, rangée dans g (propre à la requête)."""
    if "db" not in g:
        g.db = connexion()
    return g.db


def close_db(_erreur=None):
    db = g.pop("db", None)
    if db is not None:
        db.close()


def init_db():
    """Crée les tables et, si la base est vide, met les données d'exemple."""
    os.makedirs(os.path.dirname(DB_PATH), exist_ok=True)
    con = connexion()
    con.execute("PRAGMA journal_mode=WAL")   # lectures et écritures en même temps
    con.executescript(SCHEMA)
    # BEGIN IMMEDIATE : si deux processus démarrent ensemble, un seul remplit la base
    con.execute("BEGIN IMMEDIATE")
    if con.execute("SELECT COUNT(*) FROM salles").fetchone()[0] == 0:
        for nom in SALLES_EXEMPLE:
            con.execute("INSERT INTO salles (nom) VALUES (?)", (nom,))
        ids = {r["nom"]: r["id"] for r in con.execute("SELECT id, nom FROM salles")}
        valeur = lambda v: v if v.startswith("statut:") else f"salle:{ids[v]}"
        for ordre, (nom, matin, aprem) in enumerate(CLASSES_EXEMPLE):
            con.execute(
                "INSERT INTO classes (nom, ordre, matin, aprem) VALUES (?, ?, ?, ?)",
                (nom, ordre, valeur(matin), valeur(aprem)),
            )
    # Clé secrète qui signe les cookies de session : tirée au hasard une seule fois
    con.execute(
        "INSERT OR IGNORE INTO reglages (cle, valeur) VALUES ('secret_key', ?)",
        (secrets.token_hex(32),),
    )
    if con.execute("SELECT COUNT(*) FROM mots").fetchone()[0] == 0:
        con.executemany("INSERT INTO mots (texte) VALUES (?)", [(m,) for m in MOTS])
    con.commit()
    con.close()


def init_app(app):
    app.teardown_appcontext(close_db)   # ferme la connexion à la fin de chaque requête
    init_db()
    con = connexion()
    app.secret_key = con.execute(
        "SELECT valeur FROM reglages WHERE cle = 'secret_key'").fetchone()["valeur"]
    con.close()


# ---------- Réglages (petit mot affiché, compte admin…) ----------

def lire_reglage(cle, defaut=None):
    r = get_db().execute("SELECT valeur FROM reglages WHERE cle = ?", (cle,)).fetchone()
    return r["valeur"] if r else defaut


def ecrire_reglage(cle, valeur):
    db = get_db()
    db.execute(
        "INSERT INTO reglages (cle, valeur) VALUES (?, ?) "
        "ON CONFLICT(cle) DO UPDATE SET valeur = excluded.valeur",
        (cle, valeur),
    )
    db.commit()


# ---------- Petit mot ----------

def mot_au_hasard(different_de=None):
    mots = [r["texte"] for r in get_db().execute("SELECT texte FROM mots")]
    choix = [m for m in mots if m != different_de] or mots
    return random.choice(choix) if choix else ""


def mot_actuel():
    """Le mot affiché. S'il n'y en a pas encore, on en tire un et on le garde."""
    mot = lire_reglage("mot")
    if not mot:
        mot = mot_au_hasard()
        ecrire_reglage("mot", mot)
    return mot


# ---------- Ce que la télé affiche ----------

def libelle(valeur, salles):
    """Transforme 'salle:3' ou 'statut:entreprise' en texte lisible + son type."""
    if valeur and valeur.startswith("salle:"):
        nom = salles.get(int(valeur.split(":")[1]))
        if nom:
            return {"texte": nom, "type": "salle"}
    if valeur and valeur.startswith("statut:"):
        texte = STATUTS.get(valeur.split(":")[1])
        if texte:
            return {"texte": texte, "type": "statut"}
    return {"texte": "—", "type": "vide"}


def etat_tv():
    db = get_db()
    salles = {r["id"]: r["nom"] for r in db.execute("SELECT id, nom FROM salles")}
    classes = [
        {
            "classe": c["nom"],
            "matin": libelle(c["matin"], salles),
            "aprem": libelle(c["aprem"], salles),
        }
        for c in db.execute("SELECT * FROM classes ORDER BY ordre, id")
    ]
    return {"mot": mot_actuel(), "classes": classes}


# ---------- Fonctions du panel admin ----------

MOMENTS = ("matin", "aprem")   # les seules colonnes modifiables (liste blanche)

# Les trois listes gérées dans l'admin : table -> (colonne du texte, longueur max)
LISTES = {
    "classes": ("nom", 40),
    "salles": ("nom", 40),
    "mots": ("texte", 160),
}


def lister(table):
    """Toutes les lignes d'une liste, dans l'ordre d'affichage."""
    ordre = {"classes": "ordre, id", "salles": "nom COLLATE NOCASE",
             "mots": "id DESC"}[table]
    return get_db().execute(f"SELECT * FROM {table} ORDER BY {ordre}").fetchall()


def ajouter(table, texte):
    col, _ = LISTES[table]
    db = get_db()
    if table == "classes":
        suivant = db.execute("SELECT COALESCE(MAX(ordre), -1) + 1 FROM classes").fetchone()[0]
        db.execute("INSERT INTO classes (nom, ordre) VALUES (?, ?)", (texte, suivant))
    else:
        db.execute(f"INSERT INTO {table} ({col}) VALUES (?)", (texte,))
    db.commit()


def renommer(table, id_, texte):
    col, _ = LISTES[table]
    db = get_db()
    db.execute(f"UPDATE {table} SET {col} = ? WHERE id = ?", (texte, id_))
    db.commit()


def supprimer(table, id_):
    db = get_db()
    if table == "salles":
        # La salle disparaît aussi des classes qui l'utilisaient
        for moment in MOMENTS:
            db.execute(f"UPDATE classes SET {moment} = NULL WHERE {moment} = ?",
                       (f"salle:{id_}",))
    db.execute(f"DELETE FROM {table} WHERE id = ?", (id_,))
    db.commit()


def deplacer_classe(id_, sens):
    """sens = -1 pour monter, +1 pour descendre."""
    db = get_db()
    ids = [r["id"] for r in db.execute("SELECT id FROM classes ORDER BY ordre, id")]
    if id_ not in ids:
        return
    i = ids.index(id_)
    j = i + sens
    if 0 <= j < len(ids):
        ids[i], ids[j] = ids[j], ids[i]
        for ordre, cid in enumerate(ids):   # on renumérote proprement 0, 1, 2…
            db.execute("UPDATE classes SET ordre = ? WHERE id = ?", (ordre, cid))
        db.commit()


def valeur_valide(valeur):
    """Accepte seulement '', 'salle:<id existant>' ou 'statut:<code connu>'."""
    if valeur == "":
        return True
    if valeur.startswith("statut:"):
        return valeur.split(":", 1)[1] in STATUTS
    if valeur.startswith("salle:") and valeur.split(":", 1)[1].isdigit():
        id_ = int(valeur.split(":", 1)[1])
        return get_db().execute("SELECT 1 FROM salles WHERE id = ?", (id_,)).fetchone() is not None
    return False


def affecter(classe_id, moment, valeur):
    if moment not in MOMENTS:
        raise ValueError("moment inconnu")
    db = get_db()
    db.execute(f"UPDATE classes SET {moment} = ? WHERE id = ?", (valeur or None, classe_id))
    db.commit()


def conflits():
    """Salles prises par plusieurs classes au même moment.
    Renvoie les phrases d'alerte et les cases (classe_id, moment) à surligner."""
    db = get_db()
    salles = {r["id"]: r["nom"] for r in db.execute("SELECT id, nom FROM salles")}
    classes = db.execute("SELECT id, nom, matin, aprem FROM classes ORDER BY ordre, id").fetchall()
    alertes, cases = [], []
    for moment, quand in (("matin", "le matin"), ("aprem", "l’après-midi")):
        par_salle = {}
        for c in classes:
            v = c[moment]
            if v and v.startswith("salle:"):
                par_salle.setdefault(v, []).append(c)
        for v, liste in par_salle.items():
            if len(liste) > 1:
                nom = salles.get(int(v.split(":")[1]), "?")
                noms = " et ".join(c["nom"] for c in liste)
                alertes.append(f"{nom} est prise par {noms} {quand}.")
                cases += [[c["id"], moment] for c in liste]
    return {"alertes": alertes, "cases": cases}
