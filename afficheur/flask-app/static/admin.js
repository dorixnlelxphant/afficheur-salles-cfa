// Page "Affichage du jour" : enregistre chaque liste déroulante dès qu'on la change.

const jeton = document.querySelector('meta[name="csrf"]').content;
const zoneEtat = document.getElementById("etat");
const zoneAlerte = document.getElementById("alerte");

// Surligne en orange les cases dont la salle est prise deux fois
function montrerConflits(resultat) {
  document.querySelectorAll("select[data-classe]").forEach((s) => s.classList.remove("conflit"));
  for (const [classeId, moment] of resultat.cases) {
    const select = document.querySelector(
      `select[data-classe="${classeId}"][data-moment="${moment}"]`);
    if (select) select.classList.add("conflit");
  }
  zoneAlerte.textContent = resultat.alertes.join(" ");
  zoneAlerte.hidden = resultat.alertes.length === 0;
}

async function enregistrer(select) {
  const ligne = select.closest(".ligne-planning");
  const classe = ligne.querySelector(".nom-classe").textContent;
  const texte = select.options[select.selectedIndex].text;
  const quand = select.dataset.moment === "matin" ? "le matin" : "l’après-midi";
  zoneEtat.textContent = "Enregistrement…";

  try {
    const reponse = await fetch("/admin/api/affectation", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-CSRF-Token": jeton },
      body: JSON.stringify({
        classe_id: Number(select.dataset.classe),
        moment: select.dataset.moment,
        valeur: select.value,
      }),
    });
    // Session expirée : le serveur nous a renvoyés vers le login
    const json = (reponse.headers.get("content-type") || "").includes("json");
    if (reponse.redirected || (reponse.status === 400 && !json)) {
      zoneEtat.textContent = "Session expirée : reconnexion…";
      location.href = "/login";
      return;
    }
    if (!reponse.ok) throw new Error();
    montrerConflits(await reponse.json());
    zoneEtat.textContent = `${classe} : ${texte} ${quand}. La télé est à jour.`;
  } catch (e) {
    zoneEtat.textContent = "Échec de l’enregistrement. Vérifiez la connexion et réessayez.";
  }
}

document.querySelectorAll("select[data-classe]").forEach((select) => {
  select.addEventListener("change", () => enregistrer(select));
});

montrerConflits(CONFLITS);
