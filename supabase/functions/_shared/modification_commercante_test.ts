import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { secretAuth } from "./code_pin.ts";
import { ErreurHttp } from "./http.ts";
import { modifierCommercante } from "./modification_commercante.ts";
import type { Client } from "./supabase.ts";

const POIVRE = "poivre-de-test-suffisamment-long";
const SUPER = { id: "admin-1", role: "super_admin" };
const SUPPORT = { id: "admin-2", role: "support" };

type Ligne = Record<string, unknown>;

/** Faux client service_role : tables en mémoire, juste ce que la fonction utilise. */
function monde(options: { erreurAuth?: { code?: string }; roleCible?: string } = {}) {
  const tables: Record<string, Ligne[]> = {
    commercantes: [{ id: "c1", utilisateur_id: "u1", nom_ar: "مريم", nom_fr: "Mariem", telephone: "22244112233", ville: "Nouakchott" }],
    profils: [
      { id: "u1", nom_ar: "مريم", nom_fr: "Mariem", telephone: "22244112233", role_plateforme: options.roleCible ?? "aucun" },
      { id: "u2", nom_fr: "Autre", telephone: "22236000000", role_plateforme: "aucun" },
    ],
    boutiques: [
      { id: "b1", commercante_id: "c1", nom_fr: "Poisson", slug: "poisson" },
      { id: "b2", commercante_id: "c2", nom_fr: "Voiles", slug: "voiles" },
    ],
    domaines_boutique: [
      { id: "d1", boutique_id: "b1", principal: true, sous_domaine: "poisson", domaine_personnalise: null },
      { id: "d2", boutique_id: "b2", principal: true, sous_domaine: "voiles", domaine_personnalise: "voiles.mr" },
    ],
    journal_audit: [],
  };
  const auth: { id: string; attributs: Ligne }[] = [];
  const verrousLeves: string[] = [];

  function requete(table: string) {
    const filtres: ((l: Ligne) => boolean)[] = [];
    let valeurs: Ligne | null = null;
    const lignes = () => tables[table].filter((l) => filtres.every((f) => f(l)));
    const executer = () => {
      const trouvees = lignes();
      if (valeurs) trouvees.forEach((l) => Object.assign(l, valeurs));
      return { data: trouvees.map((l) => ({ ...l })), error: null };
    };
    const q = {
      select: () => q,
      limit: () => q,
      eq: (cle: string, v: unknown) => (filtres.push((l) => l[cle] === v), q),
      neq: (cle: string, v: unknown) => (filtres.push((l) => l[cle] !== v), q),
      update: (v: Ligne) => (valeurs = v, q),
      insert: (v: Ligne) => (tables[table].push(v), Promise.resolve({ error: null })),
      maybeSingle: () => Promise.resolve({ data: executer().data[0] ?? null, error: null }),
      then: (ok: (r: unknown) => unknown) => Promise.resolve(executer()).then(ok),
    };
    return q;
  }

  const service = {
    from: requete,
    rpc: (_nom: string, args: { p_identifiant: string }) => (verrousLeves.push(args.p_identifiant), Promise.resolve({})),
    auth: {
      admin: {
        updateUserById: (id: string, attributs: Ligne) => {
          if (options.erreurAuth) return Promise.resolve({ error: options.erreurAuth });
          auth.push({ id, attributs });
          return Promise.resolve({ error: null });
        },
      },
    },
  } as unknown as Client;

  return { service, tables, auth, verrousLeves };
}

async function refuse(promesse: Promise<unknown>, code: string) {
  const e = await assertRejects(() => promesse, ErreurHttp);
  assertEquals(e.code, code);
}

Deno.test("contacts et noms : mis à jour sans toucher aux identifiants de connexion", async () => {
  const m = monde();
  const r = await modifierCommercante(m.service, SUPPORT, {
    commercante_id: "c1",
    compte: { nom_fr: "Mariem Mint Ahmed", whatsapp: "46 77 88 99", ville: "" },
  }, POIVRE);
  assertEquals(r, { telephone: "22244112233", code: null, lien_whatsapp: null });
  assertEquals(m.tables.commercantes[0].nom_fr, "Mariem Mint Ahmed");
  assertEquals(m.tables.commercantes[0].whatsapp, "22246778899");
  assertEquals(m.tables.commercantes[0].ville, null);
  assertEquals(m.tables.profils[0].nom_fr, "Mariem Mint Ahmed");
  assertEquals(m.auth, []);
});

Deno.test("nouveau code seul : mot de passe changé, email Auth inchangé, verrou levé", async () => {
  const m = monde();
  const r = await modifierCommercante(m.service, SUPPORT, { commercante_id: "c1", compte: { code: "4821" } }, POIVRE);
  assertEquals(r.code, "4821");
  assert(r.lien_whatsapp?.startsWith("https://wa.me/22244112233?"));
  assertEquals(m.auth, [{ id: "u1", attributs: { password: await secretAuth("22244112233@tel.invalid", "4821", POIVRE) } }]);
  assertEquals(m.verrousLeves, ["m:22244112233"]);
  assert(!JSON.stringify(m.tables.journal_audit).includes("4821"), "le code ne doit pas être journalisé");
});

Deno.test("nouveau numéro : email Auth et secret recalculés ensemble, code généré si absent", async () => {
  const m = monde();
  const r = await modifierCommercante(m.service, SUPER, { commercante_id: "c1", compte: { telephone: "33445566" } }, POIVRE);
  assertEquals(r.telephone, "22233445566");
  assert(/^[0-9]{4}$/.test(r.code!));
  assertEquals(m.auth[0].attributs.email, "22233445566@tel.invalid");
  assertEquals(m.auth[0].attributs.password, await secretAuth("22233445566@tel.invalid", r.code!, POIVRE));
  assertEquals(m.tables.commercantes[0].telephone, "22233445566");
  assertEquals(m.tables.profils[0].telephone, "22233445566");
  assertEquals(m.verrousLeves, ["m:22244112233", "m:22233445566"]);
});

Deno.test("nouveau numéro : réservé au super admin", async () => {
  const m = monde();
  await refuse(modifierCommercante(m.service, SUPPORT, { commercante_id: "c1", compte: { telephone: "33445566" } }, POIVRE), "reserve_super_admin");
  assertEquals(m.tables.commercantes[0].telephone, "22244112233");
});

Deno.test("nouveau numéro : refusé s'il appartient à un autre compte", async () => {
  const m = monde();
  await refuse(modifierCommercante(m.service, SUPER, { commercante_id: "c1", compte: { telephone: "36000000" } }, POIVRE), "telephone_deja_utilise");
  assertEquals(m.auth, []);
});

Deno.test("échec Auth : toutes les écritures en base sont annulées", async () => {
  const m = monde({ erreurAuth: { code: "email_exists" } });
  await refuse(
    modifierCommercante(m.service, SUPER, {
      commercante_id: "c1",
      compte: { telephone: "33445566", nom_fr: "Nouveau nom" },
      boutiques: [{ id: "b1", sous_domaine: "poisson-frais", nom_fr: "Poisson frais" }],
    }, POIVRE),
    "telephone_deja_utilise",
  );
  assertEquals(m.tables.commercantes[0].telephone, "22244112233");
  assertEquals(m.tables.commercantes[0].nom_fr, "Mariem");
  assertEquals(m.tables.profils[0].telephone, "22244112233");
  assertEquals(m.tables.boutiques[0].slug, "poisson");
  assertEquals(m.tables.boutiques[0].nom_fr, "Poisson");
  assertEquals(m.tables.domaines_boutique[0].sous_domaine, "poisson");
  assertEquals(m.tables.journal_audit, []);
});

Deno.test("sous-domaine : écrit dans la boutique et dans son domaine", async () => {
  const m = monde();
  await modifierCommercante(m.service, SUPER, { commercante_id: "c1", boutiques: [{ id: "b1", sous_domaine: "Poisson-Frais" }] }, POIVRE);
  assertEquals(m.tables.boutiques[0].slug, "poisson-frais");
  assertEquals(m.tables.domaines_boutique[0].sous_domaine, "poisson-frais");
});

Deno.test("sous-domaine : pris, réservé ou mal formé → refusé", async () => {
  const essai = (sous: string, code: string) =>
    refuse(modifierCommercante(monde().service, SUPER, { commercante_id: "c1", boutiques: [{ id: "b1", sous_domaine: sous }] }, POIVRE), code);
  await essai("voiles", "sous_domaine_deja_utilise");
  await essai("admin", "sous_domaine_invalide");
  await essai("poisson frais", "sous_domaine_invalide");
  await essai("", "sous_domaine_invalide");
});

Deno.test("domaine personnalisé : normalisé, effaçable, unique", async () => {
  const m = monde();
  const poser = (valeur: string) =>
    modifierCommercante(m.service, SUPER, { commercante_id: "c1", boutiques: [{ id: "b1", domaine_personnalise: valeur }] }, POIVRE);
  await poser("https://Poisson.MR/");
  assertEquals(m.tables.domaines_boutique[0].domaine_personnalise, "poisson.mr");
  await poser("");
  assertEquals(m.tables.domaines_boutique[0].domaine_personnalise, null);
  await refuse(poser("voiles.mr"), "domaine_deja_utilise");
  await refuse(poser("pas un domaine"), "domaine_invalide");
});

Deno.test("boutique d'une autre commerçante : introuvable", async () => {
  const m = monde();
  await refuse(modifierCommercante(m.service, SUPER, { commercante_id: "c1", boutiques: [{ id: "b2", nom_fr: "Volée" }] }, POIVRE), "boutique_introuvable");
  assertEquals(m.tables.boutiques[1].nom_fr, "Voiles");
});

Deno.test("compte de l'équipe éditeur : jamais modifiable par ce chemin", async () => {
  const m = monde({ roleCible: "super_admin" });
  await refuse(modifierCommercante(m.service, SUPPORT, { commercante_id: "c1", compte: { code: "0000" } }, POIVRE), "acces_refuse");
  assertEquals(m.auth, []);
});

Deno.test("validations : code, email, noms", async () => {
  const essai = (compte: Ligne, code: string) =>
    refuse(modifierCommercante(monde().service, SUPER, { commercante_id: "c1", compte }, POIVRE), code);
  await essai({ code: "12a4" }, "code_invalide");
  await essai({ email: "pas-un-email" }, "email_invalide");
  await essai({ nom_ar: "", nom_fr: "" }, "nom_requis");
});
