import type { Tables } from '@/types/database'

type Domaine = Pick<Tables<'domaines_boutique'>, 'sous_domaine' | 'domaine_personnalise' | 'statut_dns'>

const DOMAINE_BASE = (import.meta.env.VITE_DOMAINE_BASE as string | undefined) || 'localhost'

/** Adresse publique d'une boutique : domaine personnalisé vérifié, sinon sous-domaine de la plateforme. */
export function urlBoutique(domaine: Domaine, base = DOMAINE_BASE): string {
  if (domaine.domaine_personnalise && domaine.statut_dns === 'verifie') return `https://${domaine.domaine_personnalise}`
  // En développement, app_boutique écoute sur le port 5174.
  if (base === 'localhost') return `http://${domaine.sous_domaine}.localhost:5174`
  return `https://${domaine.sous_domaine}.${base}`
}
