import { Link } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { formaterMontant, nomLocalise, pourcentageRemise, urlImage } from '@/lib/format'
import { useBoutique } from '@/features/boutique/BoutiqueProvider'
import type { ProduitPublic } from './api'

/** Style « vitrine mobile » : cartes sans bordure ; seul le thème « ombre » garde une ombre légère. */
const STYLES = {
  bordure: '',
  ombre: 'shadow-sm',
  minimal: '',
} as const

/**
 * Carte produit : grande photo portrait (3:4) sans cadre, nom sur deux lignes au plus, prix en gras ;
 * en promotion : prix en rouge, pastille « -20 % » et ancien prix barré. Mention « épuisé » sur la photo.
 */
export function ProductCard({ produit }: { produit: ProduitPublic }) {
  const { t, i18n } = useTranslation()
  const { boutique, mise } = useBoutique()
  const image = urlImage(produit.image_url, 400)
  const nom = nomLocalise(produit, i18n.language)
  const promo = produit.en_promo === true
  const remise = promo ? pourcentageRemise(produit.prix_min, produit.prix_normal_min) : 0
  return (
    <Link to={`/produit/${produit.slug}`} className={`group block overflow-hidden rounded-boutique ${STYLES[mise.styleCarte]}`}>
      <div className="relative aspect-[3/4] overflow-hidden rounded-boutique bg-surface">
        {image && <img src={image} alt={nom} loading="lazy" decoding="async" className="h-full w-full object-cover transition duration-300 group-hover:scale-105" />}
        {produit.epuise && <span className="absolute inset-x-0 bottom-0 bg-black/60 py-1 text-center text-xs text-white">{t('produit.epuise')}</span>}
      </div>
      <div className="px-1 pb-1 pt-2">
        <h3 className="line-clamp-2 text-[13px] leading-snug text-texte">{nom}</h3>
        <p className="mt-1 flex flex-wrap items-center gap-x-1.5 gap-y-0.5">
          {remise > 0 && <span dir="ltr" className="rounded bg-red-600/10 px-1 py-0.5 text-[11px] font-semibold leading-none text-red-600">-{remise}%</span>}
          <span className={`text-base font-bold ${promo ? 'text-red-600' : 'text-texte'}`}>{formaterMontant(produit.prix_min ?? 0, boutique.devise, i18n.language)}</span>
          {promo && remise > 0 && produit.prix_normal_min != null && (
            <s className="text-xs text-discret">{formaterMontant(produit.prix_normal_min, boutique.devise, i18n.language)}</s>
          )}
        </p>
      </div>
    </Link>
  )
}

export function GrilleProduits({ produits }: { produits: ProduitPublic[] }) {
  const { mise } = useBoutique()
  return (
    <div className={`grid grid-cols-2 gap-x-2 gap-y-4 sm:grid-cols-3 sm:gap-x-3 ${mise.grille === 3 ? 'lg:grid-cols-4' : 'lg:grid-cols-3'}`}>
      {produits.map((p) => <ProductCard key={p.id as string} produit={p} />)}
    </div>
  )
}
