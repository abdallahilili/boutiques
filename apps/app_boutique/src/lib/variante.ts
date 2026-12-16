import type { ProduitPublic, VariantePublique } from '@/features/catalogue/api'
import { nomLocalise } from './format'

export type Dimension = 'modele' | 'couleur' | 'taille'
export const DIMENSIONS = ['modele', 'couleur', 'taille'] as const

export function nomDimension(v: VariantePublique, dimension: Dimension, langue: string): string {
  return nomLocalise({ nom_ar: v[`${dimension}_nom_ar`], nom_fr: v[`${dimension}_nom_fr`] }, langue)
}

/** Libellé d'une ligne de panier : produit puis modèle, couleur et taille. */
export function libelleVariante(produit: ProduitPublic, variante: VariantePublique | undefined, langue: string): string {
  return [nomLocalise(produit, langue), ...(variante ? DIMENSIONS.map((d) => nomDimension(variante, d, langue)).filter(Boolean) : [])].join(' - ')
}
