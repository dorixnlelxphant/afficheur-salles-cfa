# Afficheur de salles

Affichage des salles de cours sur la télé d'accueil d'un CFA, piloté par un Raspberry Pi,
avec un panel d'administration web pour modifier l'affichage en direct.

Refonte complète d'un affichage existant tombé en panne : application, conteneurisation,
sécurisation et déploiement.

![Écran télé](docs/images/ecran-tv.png)

> **Statut :** application terminée et testée en environnement virtualisé (Debian 12).
> Déploiement sur le Raspberry Pi à venir.

## Fonctionnalités

- **Écran télé** : salle du matin et de l'après-midi pour chaque classe, heure, date et petit mot du jour, mise à jour automatique
- **Panel admin** : connexion sécurisée, choix des salles en direct, gestion des classes, des salles et des petits mots, alerte si une salle est prise deux fois

![Panel admin](docs/images/admin-affichage.png)

## Architecture

![Schéma d'architecture](docs/images/schema-architecture.png)

| Couche | Technologie |
|---|---|
| Système | Raspberry Pi OS Lite (ARM64) |
| Conteneurs | Docker Engine, Docker Compose |
| Web | Nginx, Gunicorn, Flask (Python) |
| Données | SQLite |
| Affichage | Xorg + Chromium en mode kiosque |
| Sécurité | SSH sur port personnalisé, pare-feu UFW, Fail2ban |

## Documentation

- [Documentation technique (PDF)](docs/documentation-technique.pdf) : architecture, installation, application, sécurité, déploiement, exploitation
- [Schéma d'architecture (PDF)](docs/schema-architecture.pdf)

## Contenu du dépôt

```
afficheur/   application (Docker Compose, Nginx, Flask)
kiosque/     lancement de Chromium en plein écran sur la télé
scripts/     audit, déploiement et retour arrière
docs/        documentation technique et schéma
```

## Auteur

Dorian Ponsada
