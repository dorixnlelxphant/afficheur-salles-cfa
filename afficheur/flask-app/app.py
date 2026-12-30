import hmac
import secrets
from datetime import timedelta
from functools import wraps

import sqlite3

from flask import (Flask, abort, flash, jsonify, redirect, render_template,
                   request, session, url_for)
from werkzeug.security import check_password_hash, generate_password_hash

import db

app = Flask(__name__)
app.json.ensure_ascii = False   # JSON lisible : "réseau" au lieu de "r\u00e9seau"
app.config.update(
    SESSION_COOKIE_HTTPONLY=True,       # le cookie n'est pas lisible par du JavaScript
    SESSION_COOKIE_SAMESITE="Lax",      # pas envoyé par les formulaires d'autres sites
    PERMANENT_SESSION_LIFETIME=timedelta(hours=10),   # déconnexion après une journée
)
db.init_app(app)                # crée la base (et la clé secrète) si besoin

# Hash bidon : quand l'identifiant est faux, on vérifie quand même un mot de passe,
# pour que la réponse prenne le même temps (on ne devine pas les identifiants).
HASH_BIDON = generate_password_hash(secrets.token_hex(16))


# ---------- Protection CSRF ----------
# Chaque session reçoit un jeton secret. Tout formulaire (POST) doit le renvoyer :
# un site piégé ne le connaît pas, donc il ne peut pas agir à votre place.

def jeton_csrf():
    if "csrf" not in session:
        session["csrf"] = secrets.token_hex(16)
    return session["csrf"]


app.jinja_env.globals["jeton_csrf"] = jeton_csrf


@app.before_request
def verifier_csrf():
    if request.method == "POST":
        envoye = request.form.get("csrf") or request.headers.get("X-CSRF-Token", "")
        if not hmac.compare_digest(envoye, session.get("csrf", "")):
            abort(400, "Formulaire expiré : rechargez la page et recommencez.")


# ---------- Connexion ----------

def login_requis(vue):
    """À mettre devant chaque page d'admin : renvoie au login si on n'est pas connecté."""
    @wraps(vue)
    def verifiee(*args, **kwargs):
        if not session.get("admin"):
            return redirect(url_for("login"))
        return vue(*args, **kwargs)
    return verifiee


@app.route("/login", methods=["GET", "POST"])
def login():
    compte = db.lire_reglage("admin_user")
    if not compte:
        return render_template("login.html", erreur="Le compte admin n'est pas encore créé."), 503

    if request.method == "GET":
        return render_template("login.html")

    identifiant = request.form.get("identifiant", "")
    mdp = request.form.get("motdepasse", "")
    bon_identifiant = hmac.compare_digest(identifiant, compte)
    hash_a_tester = db.lire_reglage("admin_hash") if bon_identifiant else HASH_BIDON
    bon_mdp = check_password_hash(hash_a_tester, mdp)

    if bon_identifiant and bon_mdp:
        session.clear()                  # nouvelle session propre
        session.permanent = True
        session["admin"] = True
        return redirect(url_for("admin"))

    # Échec : code 401, que Nginx écrit dans ses logs et que Fail2ban surveillera
    return render_template("login.html",
                           erreur="Identifiant ou mot de passe incorrect."), 401


@app.route("/logout", methods=["POST"])
def logout():
    session.clear()
    return redirect(url_for("login"))


# ---------- Pages ----------

@app.route("/")
def accueil():
    return redirect(url_for("tv"))


@app.route("/tv")
def tv():
    """L'écran de la télé. La page se remplit ensuite toute seule via /api/tv."""
    return render_template("tv.html")


@app.route("/api/tv")
def api_tv():
    """Tout ce que la télé doit afficher, en JSON."""
    return jsonify(db.etat_tv())


# ---------- Panel admin : affichage du jour ----------

@app.route("/admin")
@login_requis
def admin():
    return render_template(
        "affichage.html",
        classes=db.lister("classes"),
        salles=db.lister("salles"),
        statuts=db.STATUTS,
        mot=db.mot_actuel(),
        conflits=db.conflits(),
    )


@app.route("/admin/api/affectation", methods=["POST"])
@login_requis
def api_affectation():
    """Appelé par admin.js dès qu'on change une liste déroulante."""
    donnees = request.get_json(silent=True) or {}
    classe_id = donnees.get("classe_id")
    moment = donnees.get("moment")
    valeur = donnees.get("valeur", "")
    if (not isinstance(classe_id, int) or moment not in db.MOMENTS
            or not isinstance(valeur, str) or not db.valeur_valide(valeur)):
        return jsonify({"erreur": "Choix invalide."}), 400
    db.affecter(classe_id, moment, valeur)
    return jsonify(db.conflits())


@app.route("/admin/mot/hasard", methods=["POST"])
@login_requis
def mot_hasard():
    db.ecrire_reglage("mot", db.mot_au_hasard(different_de=db.mot_actuel()))
    flash("Nouveau petit mot affiché sur la télé.")
    return redirect(url_for("admin"))


@app.route("/admin/mot/perso", methods=["POST"])
@login_requis
def mot_perso():
    texte = request.form.get("texte", "").strip()
    if not texte:
        flash("Écrivez un mot avant de l’afficher.", "erreur")
    elif len(texte) > 160:
        flash("Ce mot est trop long : 160 caractères maximum.", "erreur")
    else:
        db.ecrire_reglage("mot", texte)
        flash("Votre mot est affiché sur la télé.")
    return redirect(url_for("admin"))


# ---------- Panel admin : classes, salles et petits mots ----------
# Les trois listes marchent pareil : ajouter, modifier, supprimer.

NOMS = {"classes": ("la classe", "Classe"), "salles": ("la salle", "Salle"),
        "mots": ("le petit mot", "Petit mot")}


def page_de(liste):
    """Après une action, on revient sur la bonne page, au bon endroit."""
    if liste == "mots":
        return redirect(url_for("mots"))
    return redirect(url_for("classes_salles") + "#" + liste)


def texte_saisi(liste):
    """Lit le texte du formulaire et le vérifie. Renvoie None (et un message) s'il ne va pas."""
    texte = request.form.get("texte", "").strip()
    _, maxi = db.LISTES[liste]
    if not texte:
        flash("Le champ est vide.", "erreur")
        return None
    if len(texte) > maxi:
        flash(f"Trop long : {maxi} caractères maximum.", "erreur")
        return None
    return texte


@app.route("/admin/classes")
@login_requis
def classes_salles():
    return render_template("classes.html", classes=db.lister("classes"),
                           salles=db.lister("salles"),
                           modifier=request.args.get("modifier"),
                           supprimer=request.args.get("supprimer"))


@app.route("/admin/mots")
@login_requis
def mots():
    return render_template("mots.html", mots=db.lister("mots"),
                           modifier=request.args.get("modifier"),
                           supprimer=request.args.get("supprimer"))


@app.route("/admin/<liste>/ajouter", methods=["POST"])
@login_requis
def ajouter(liste):
    if liste not in db.LISTES:
        abort(404)
    texte = texte_saisi(liste)
    if texte:
        try:
            db.ajouter(liste, texte)
            flash(f"{NOMS[liste][1]} « {texte} » ajouté{'e' if liste != 'mots' else ''}.")
        except sqlite3.IntegrityError:          # nom déjà pris (UNIQUE)
            flash(f"« {texte} » existe déjà.", "erreur")
    return page_de(liste)


@app.route("/admin/<liste>/<int:id_>/modifier", methods=["POST"])
@login_requis
def modifier(liste, id_):
    if liste not in db.LISTES:
        abort(404)
    texte = texte_saisi(liste)
    if texte:
        try:
            db.renommer(liste, id_, texte)
            flash("Modification enregistrée.")
        except sqlite3.IntegrityError:
            flash(f"« {texte} » existe déjà.", "erreur")
    return page_de(liste)


@app.route("/admin/<liste>/<int:id_>/supprimer", methods=["POST"])
@login_requis
def supprimer(liste, id_):
    if liste not in db.LISTES:
        abort(404)
    db.supprimer(liste, id_)
    flash(f"{NOMS[liste][1]} supprimé{'e' if liste != 'mots' else ''}.")
    return page_de(liste)


@app.route("/admin/classes/<int:id_>/<any(monter, descendre):sens>", methods=["POST"])
@login_requis
def deplacer(id_, sens):
    db.deplacer_classe(id_, -1 if sens == "monter" else 1)
    return redirect(url_for("classes_salles") + "#classes")
