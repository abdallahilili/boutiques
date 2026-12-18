// Modification complète d'une commerçante par l'éditeur (app_admin). Le changement de numéro est
// réservé au super admin. Si le code est posé ou changé, il est retourné une fois avec un lien WhatsApp.
//
// POST { commercante_id,
//        compte?: { telephone?, code?, nom_ar?, nom_fr?, whatsapp?, email?, ville?, notes? },
//        boutiques?: [{ id, nom_ar?, nom_fr?, type_activite?, telephone?, whatsapp?, adresse?, ville?,
//                       sous_domaine?, domaine_personnalise? }] }
// Un champ absent reste inchangé ; un champ vide est effacé.
import { json, lireJson, servir } from "../_shared/http.ts";
import { exigerAdminPlateforme } from "../_shared/autorisations.ts";
import { modifierCommercante } from "../_shared/modification_commercante.ts";
import { clientService, poivrePin } from "../_shared/supabase.ts";

servir(async (req) => {
  const service = clientService();
  const admin = await exigerAdminPlateforme(req, service);
  const { data: profil } = await service.from("profils").select("role_plateforme").eq("id", admin.id).single();
  const corps = await lireJson(req);
  return json(200, await modifierCommercante(service, { id: admin.id, role: profil?.role_plateforme ?? "aucun" }, corps, poivrePin()));
});
