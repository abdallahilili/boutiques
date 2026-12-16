import { render } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import '@/i18n'
import { ProductCard } from './ProductCard'
import type { ProduitPublic } from './api'

vi.mock('@/features/boutique/BoutiqueProvider', () => ({
  useBoutique: () => ({
    boutique: { boutique_id: 'b1', devise: 'MRU' },
    mise: { entete: 'centre', grille: 2, styleCarte: 'bordure' },
  }),
}))
vi.mock('@/features/panier/PanierProvider', () => ({ usePanier: () => ({ ajouter: vi.fn() }) }))

const produit = (extra: Partial<ProduitPublic> = {}): ProduitPublic => ({
  id: 'p1', slug: 'sac', nom_ar: 'حقيبة', nom_fr: 'Sac', prix_min: 800, prix_normal_min: 1000, en_promo: true, epuise: false, image_url: 'b1/p1/photo.jpg',
  ...extra,
}) as ProduitPublic

function rendre(p: ProduitPublic) {
  return render(<MemoryRouter><ProductCard produit={p} /></MemoryRouter>).container
}

describe('ProductCard (style vitrine mobile)', () => {
  it('promotion : pastille de remise, prix en couleur et ancien prix barré', () => {
    const c = rendre(produit())
    expect(c.textContent).toContain('-20%')
    expect(c.querySelector('s')).not.toBeNull()
    expect(c.querySelector('.text-promo.font-bold')).not.toBeNull()
  })

  it('sans promotion : prix simple, ni pastille ni prix barré', () => {
    const c = rendre(produit({ en_promo: false, prix_normal_min: 800 }))
    expect(c.textContent).not.toContain('%')
    expect(c.querySelector('s')).toBeNull()
    expect(c.querySelector('.text-promo')).toBeNull()
  })

  it('photo 3:4 avant chargement, lien sans bordure ; mention épuisé sur la photo', () => {
    const c = rendre(produit({ epuise: true }))
    expect(c.querySelector('[class*="aspect-[3/4]"]')).not.toBeNull()
    expect(c.querySelector('a')?.className).not.toContain('border')
    expect(c.querySelector('[class*="bg-black/60"]')).not.toBeNull()
  })
})
