// Modification complète d'une commerçante par l'éditeur : contacts, noms, identifiants de connexion,
// fiche de ses boutiques et noms de domaine.
//
// Le secret Auth dépend du numéro (voir code_pin.ts) : changer le numéro impose de poser un code en même temps.
// Le changement Auth est fait en dernier, car l'ancien mot de passe ne peut pas être restauré ; si une étape
// échoue, les écritures en base déjà faites sont annulées.
import { emailTechnique, estCodePinValide, genererCodePin, secretAuth } from "./code_pin.ts";
import { normaliserDomaine } from "./dns.ts";
import { ErreurHttp, texte } from "./http.ts";
import type { Client } from "./supabase.ts";
import { estTelephoneValide, normaliserTelephone } from "./telephone.ts";
import { lienWhatsapp, messageCodeModifie } from "./whatsapp.ts";

// Même liste que prive.slugs_reserves() en base.
const SOUS_DOMAINES_RESERVES = [
  "www", "admin", "api", "app", "mail", "support", "static", "cdn",
  "boutique", "boutiques", "shop", "staging", "dev",
];

type Ligne = Record<string, unknown>;

export interface Appelant {
  id: string;
  role: string;
}

export interface Resultat {
  telephone: string;
  code: string | null;
  lien_whatsapp: string | null;
}

function invalide(code: string): never {
  throw new ErreurHttp(400, code);
}

/** Champs présents dans `source` parmi `champs` (texte rogné, vide → null). Un champ absent reste inchangé. */
function lireChamps(source: Ligne, champs: Record<string, number>): Ligne {
  const lus: Ligne = {};
  for (const [cle, max] of Object.entries(champs)) {
    if (cle in source) lus[cle] = texte(source, cle, max);
  }
  return lus;
}

function normaliserWhatsapp(champs: Ligne): void {
  if (typeof champs.whatsapp !== "string") return;
  champs.whatsapp = normaliserTelephone(champs.whatsapp);
  if (!estTelephoneValide(champs.whatsapp as string)) invalide("whatsapp_invalide");
}

function exigerUnNom(actuel: Ligne, champs: Ligne): void {
  const fusion = { ...actuel, ...champs };
  if (!fusion.nom_ar && !fusion.nom_fr) invalide("nom_requis");
}

interface PlanBoutique {
  id: string;
  champs: Ligne;
  domaine: Ligne;
  domaineActuel: Ligne | null;
  actuel: Ligne;
}

async function preparerBoutique(service: Client, commercanteId: string, saisie: unknown): Promise<PlanBoutique> {
  if (saisie === null || typeof saisie !== "object" || Array.isArray(saisie)) invalide("donnees_invalides");
  const source = saisie as Ligne;
  const id = texte(source, "id", 36) ?? invalide("donnees_invalides");

  const { data: actuel } = await service.from("boutiques").select("*")
    .eq("id", id).eq("commercante_id", commercanteId).maybeSingle();
  if (!actuel) throw new ErreurHttp(404, "boutique_introuvable");

  const champs = lireChamps(source, {
    nom_ar: 120, nom_fr: 120, type_activite: 80, telephone: 30, whatsapp: 30, adresse: 300, ville: 80,
  });
  exigerUnNom(actuel as Ligne, champs);
  normaliserWhatsapp(champs);

  const domaine: Ligne = {};
  if ("sous_domaine" in source) {
    const sous = (texte(source, "sous_domaine", 40) ?? "").toLowerCase();
    if (!/^[a-z0-9][a-z0-9-]{1,38}[a-z0-9]$/.test(sous) || SOUS_DOMAINES_RESERVES.includes(sous)) {
      invalide("sous_domaine_invalide");
    }
    const [parSlug, parDomaine] = await Promise.all([
      service.from("boutiques").select("id").eq("slug", sous).neq("id", id).limit(1),
      service.from("domaines_boutique").select("id").eq("sous_domaine", sous).neq("boutique_id", id).limit(1),
    ]);
    if (parSlug.error || parDomaine.error) throw new ErreurHttp(500, "modification_impossible");
    if (parSlug.data?.length || parDomaine.data?.length) throw new ErreurHttp(409, "sous_domaine_deja_utilise");
    champs.slug = sous;
    domaine.sous_domaine = sous;
  }
  if ("domaine_personnalise" in source) {
    const saisi = texte(source, "domaine_personnalise", 253);
    const propre = saisi ? normaliserDomaine(saisi) : null;
    if (propre !== null) {
      if (!/^[a-z0-9.-]+\.[a-z]{2,}$/.test(propre)) invalide("domaine_invalide");
      const { data: pris, error } = await service.from("domaines_boutique").select("id")
        .eq("domaine_personnalise", propre).neq("boutique_id", id).limit(1);
      if (error) throw new ErreurHttp(500, "modification_impossible");
      if (pris?.length) throw new ErreurHttp(409, "domaine_deja_utilise");
    }
    domaine.domaine_personnalise = propre;
  }

  let domaineActuel: Ligne | null = null;
  if (Object.keys(domaine).length) {
    const { data } = await service.from("domaines_boutique").select("*")
      .eq("boutique_id", id).eq("principal", true).maybeSingle();
    if (!data) throw new ErreurHttp(404, "domaine_introuvable");
    domaineActuel = data as Ligne;
  }
  return { id, champs, domaine, domaineActuel, actuel: actuel as Ligne };
}

export async function modifierCommercante(
  service: Client,
  appelant: Appelant,
  corps: Ligne,
  poivre: string,
): Promise<Resultat> {
  const commercanteId = texte(corps, "commercante_id", 36) ?? invalide("donnees_invalides");
  const { data: commercante } = await service.from("commercantes").select("*").eq("id", commercanteId).maybeSingle();
  if (!commercante) throw new ErreurHttp(404, "compte_introuvable");
  const utilisateurId = commercante.utilisateur_id as string;

  const { data: profil } = await service.from("profils").select("*").eq("id", utilisateurId).maybeSingle();
  if (!profil) throw new ErreurHttp(404, "compte_introuvable");
  // Un compte de l'équipe éditeur ne se modifie jamais par ce chemin.
  if (profil.role_plateforme !== "aucun") throw new ErreurHttp(403, "acces_refuse");

  const compte = (corps.compte ?? {}) as Ligne;
  if (typeof compte !== "object" || Array.isArray(compte)) invalide("donnees_invalides");
  const champs = lireChamps(compte, {
    nom_ar: 120, nom_fr: 120, whatsapp: 30, email: 200, ville: 80, notes: 2000,
  });
  exigerUnNom(commercante as Ligne, champs);
  normaliserWhatsapp(champs);
  if (typeof champs.email === "string" && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(champs.email)) invalide("email_invalide");

  const ancienTelephone = commercante.telephone as string;
  let telephone = ancienTelephone;
  const telephoneSaisi = texte(compte, "telephone", 30);
  if (telephoneSaisi !== null) {
    telephone = normaliserTelephone(telephoneSaisi);
    if (!estTelephoneValide(telephone)) invalide("telephone_invalide");
  }
  const changeTelephone = telephone !== ancienTelephone;
  if (changeTelephone) {
    if (appelant.role !== "super_admin") throw new ErreurHttp(403, "reserve_super_admin");
    const { data: pris } = await service.from("profils").select("id").eq("telephone", telephone).maybeSingle();
    if (pris && pris.id !== utilisateurId) throw new ErreurHttp(409, "telephone_deja_utilise");
    champs.telephone = telephone;
  }

  let code = texte(compte, "code", 10);
  if (code !== null && !estCodePinValide(code)) invalide("code_invalide");
  if (changeTelephone && code === null) code = genererCodePin();

  // Tout est validé avant la première écriture.
  const saisies = corps.boutiques ?? [];
  if (!Array.isArray(saisies)) invalide("donnees_invalides");
  const boutiques: PlanBoutique[] = [];
  for (const saisie of saisies) boutiques.push(await preparerBoutique(service, commercanteId, saisie));

  const annulations: (() => Promise<unknown>)[] = [];
  const ecrire = async (table: string, id: string, valeurs: Ligne, actuel: Ligne) => {
    if (!Object.keys(valeurs).length) return;
    const { error } = await service.from(table).update(valeurs).eq("id", id);
    if (error) {
      if (error.message?.includes("quota_depasse")) throw new ErreurHttp(409, "domaine_personnalise_hors_plan");
      if (error.code === "23505") throw new ErreurHttp(409, "valeur_deja_utilisee");
      console.error(table, error);
      throw new ErreurHttp(500, "modification_impossible");
    }
    const avant: Ligne = Object.fromEntries(Object.keys(valeurs).map((cle) => [cle, actuel[cle] ?? null]));
    annulations.push(async () => {
      await service.from(table).update(avant).eq("id", id);
      // Le trigger des domaines remet DNS/SSL à zéro quand le domaine change : on restaure leurs statuts ensuite.
      if ("domaine_personnalise" in avant) {
        await service.from(table).update({ statut_dns: actuel.statut_dns, statut_ssl: actuel.statut_ssl }).eq("id", id);
      }
    });
  };

  try {
    for (const b of boutiques) {
      if (b.domaineActuel) await ecrire("domaines_boutique", b.domaineActuel.id as string, b.domaine, b.domaineActuel);
      await ecrire("boutiques", b.id, b.champs, b.actuel);
    }
    await ecrire("commercantes", commercanteId, champs, commercante as Ligne);
    const champsProfil = Object.fromEntries(
      Object.entries(champs).filter(([cle]) => ["nom_ar", "nom_fr", "telephone", "email"].includes(cle)),
    );
    await ecrire("profils", utilisateurId, champsProfil, profil as Ligne);

    if (code !== null) {
      const email = emailTechnique({ type: "commercante", telephone });
      const password = await secretAuth(email, code, poivre);
      const { error } = await service.auth.admin.updateUserById(
        utilisateurId,
        changeTelephone ? { email, password, email_confirm: true, user_metadata: { telephone } } : { password },
      );
      if (error) {
        console.error("auth", error);
        if (error.code === "email_exists") throw new ErreurHttp(409, "telephone_deja_utilise");
        throw new ErreurHttp(500, "modification_compte_impossible");
      }
    }
  } catch (e) {
    for (const annuler of annulations.reverse()) await annuler();
    throw e;
  }

  if (code !== null) {
    for (const numero of new Set([ancienTelephone, telephone])) {
      await service.rpc("reinitialiser_tentatives_connexion", { p_identifiant: `m:${numero}` });
    }
  }
  await service.from("journal_audit").insert({
    utilisateur_id: appelant.id,
    action: "modification_commercante",
    entite: "commercantes",
    entite_id: commercanteId,
    details: {
      champs: Object.keys(champs),
      boutiques: boutiques.map((b) => ({ id: b.id, champs: [...Object.keys(b.champs), ...Object.keys(b.domaine)] })),
      code_modifie: code !== null,
    },
  });

  return {
    telephone,
    code,
    lien_whatsapp: code === null ? null : lienWhatsapp(telephone, messageCodeModifie(telephone, code)),
  };
}
