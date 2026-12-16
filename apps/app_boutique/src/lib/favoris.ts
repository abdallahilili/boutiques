import { useCallback, useSyncExternalStore } from 'react'

/** Favoris du visiteur : identifiants de produits en localStorage, une liste par boutique (sans compte). */
const cle = (boutiqueId: string) => `favoris.${boutiqueId}`
const abonnes = new Set<() => void>()

function lireBrut(boutiqueId: string): string {
  try {
    return localStorage.getItem(cle(boutiqueId)) ?? '[]'
  } catch {
    return '[]'
  }
}

function analyser(brut: string): string[] {
  try {
    const donnees: unknown = JSON.parse(brut)
    return Array.isArray(donnees) ? donnees.filter((x): x is string => typeof x === 'string') : []
  } catch {
    return []
  }
}

export function basculerFavori(boutiqueId: string, produitId: string): void {
  const liste = analyser(lireBrut(boutiqueId))
  const suivante = liste.includes(produitId) ? liste.filter((x) => x !== produitId) : [...liste, produitId]
  try {
    localStorage.setItem(cle(boutiqueId), JSON.stringify(suivante))
  } catch {
    // stockage indisponible : favori non mémorisé
  }
  abonnes.forEach((prevenir) => prevenir())
}

function abonner(prevenir: () => void): () => void {
  abonnes.add(prevenir)
  window.addEventListener('storage', prevenir)
  return () => {
    abonnes.delete(prevenir)
    window.removeEventListener('storage', prevenir)
  }
}

export function useFavoris(boutiqueId: string) {
  const brut = useSyncExternalStore(abonner, () => lireBrut(boutiqueId))
  const basculer = useCallback((produitId: string) => basculerFavori(boutiqueId, produitId), [boutiqueId])
  return { liste: analyser(brut), basculer }
}
