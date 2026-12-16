import { supabase } from '@/lib/supabase'

/** Pages statiques publiées de la boutique (pied de page et fiche produit). */
export async function chargerPages(boutiqueId: string) {
  const { data, error } = await supabase.from('pages_site_publiques').select('*').eq('boutique_id', boutiqueId).order('ordre')
  if (error) throw new Error(error.message)
  return data ?? []
}
