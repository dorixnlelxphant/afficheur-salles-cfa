// Écran télé : horloge, mise à l'échelle et mise à jour automatique.

const scene = document.getElementById("scene");
const zoneClasses = document.getElementById("classes");
const zoneMot = document.getElementById("mot");
const zoneHeure = document.getElementById("heure");
const zoneDate = document.getElementById("date");

const INTERVALLE_MAJ = 5000;   // on interroge le serveur toutes les 5 secondes
let dernierEtat = "";          // pour ne redessiner que si quelque chose a changé
let jourAffiche = new Date().getDate();

// ---------- 1. Adapter la scène 1920×1080 à la taille de l'écran ----------
function ajusterEchelle() {
  const echelle = Math.min(window.innerWidth / 1920, window.innerHeight / 1080);
  const decalageX = (window.innerWidth - 1920 * echelle) / 2;
  const decalageY = (window.innerHeight - 1080 * echelle) / 2;
  scene.style.transform =
    `translate(${decalageX}px, ${decalageY}px) scale(${echelle})`;
}
window.addEventListener("resize", ajusterEchelle);
ajusterEchelle();

// ---------- 2. Heure et date (horloge du Pi) ----------
function majHorloge() {
  const maintenant = new Date();
  zoneHeure.textContent = maintenant.toLocaleTimeString("fr-FR",
    { hour: "2-digit", minute: "2-digit" });
  const date = maintenant.toLocaleDateString("fr-FR",
    { weekday: "long", day: "numeric", month: "long", year: "numeric" });
  zoneDate.textContent = date.charAt(0).toUpperCase() + date.slice(1);

  // Passage à minuit : on recharge la page, ce qui remet tout à neuf
  if (maintenant.getDate() !== jourAffiche) {
    location.reload();
  }
}
setInterval(majHorloge, 1000);
majHorloge();

// ---------- 3. Dessiner le tableau des classes ----------
// textContent (et jamais innerHTML) : un texte saisi dans l'admin
// est toujours affiché comme du texte, jamais exécuté comme du code.
function cellule(texte, classeCss) {
  const span = document.createElement("span");
  span.textContent = texte;
  span.className = classeCss;
  return span;
}

function dessiner(etat) {
  zoneMot.textContent = etat.mot;

  // Hauteur des lignes : 92 px, réduite s'il y a beaucoup de classes
  const place = 1080 - 208 - 20 - 80 - 20;
  const hauteur = Math.min(92, Math.floor(place / Math.max(etat.classes.length, 1)));
  scene.style.setProperty("--hauteur-ligne", hauteur + "px");

  zoneClasses.replaceChildren();
  for (const c of etat.classes) {
    const ligne = document.createElement("div");
    ligne.className = "ligne";
    ligne.append(
      cellule(c.classe, "nom-classe"),
      cellule(c.matin.texte, c.matin.type),
      cellule(c.aprem.texte, c.aprem.type),
    );
    zoneClasses.append(ligne);
  }
}

// ---------- 4. Demander l'état au serveur, régulièrement ----------
async function rafraichir() {
  try {
    const reponse = await fetch("/api/tv", { cache: "no-store" });
    if (!reponse.ok) return;            // erreur serveur : on garde l'affichage actuel
    const texte = await reponse.text();
    if (texte !== dernierEtat) {        // seulement si quelque chose a changé
      dernierEtat = texte;
      dessiner(JSON.parse(texte));
    }
  } catch (erreur) {
    // Réseau coupé ou conteneur qui redémarre : on garde l'affichage actuel
  }
}
setInterval(rafraichir, INTERVALLE_MAJ);
rafraichir();
