import { useState, useSyncExternalStore } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, useNavigate } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { Chariot, Coeur, Sac } from '@/components/Icones'
import { useFavoris } from '@/lib/favoris'
import { formaterMontant, nomLocalise, pourcentageRemise, urlImage } from '@/lib/format'
import { libelleVariante } from '@/lib/variante'
import { useBoutique } from '@/features/boutique/BoutiqueProvider'
import { usePanier } from '@/features/panier/PanierProvider'
import { chargerCategories, chargerVariantes, type ProduitPublic, type VariantePublique } from './api'

const STYLES = {
  bordure: 'ring-1 ring-black/5',
  ombre: 'shadow-md',
  minimal: '',
} as const

const QUATORZE_JOURS = 14 * 86_400_000
const estRecent = (date: string | null) => !!date && Date.now() - new Date(date).getTime() < QUATORZE_JOURS

/**
 * Carte produit façon place de marché : photo à sa propre proportion (bornée), favori et couleurs posés
 * dessus, nom sur une ligne, repère (stock bas, coup de cœur, nouveauté ou catégorie), prix et ajout rapide.
 * En promotion : prix en couleur, pastille « -20 % » et ancien prix barré.
 */
export function ProductCard({ produit, variantes = [], categorie }: { produit: ProduitPublic; variantes?: VariantePublique[]; categorie?: string }) {
  const { t, i18n } = useTranslation()
  const navigate = useNavigate()
  const { boutique, mise } = useBoutique()
  const { ajouter } = usePanier()
  const { liste, basculer } = useFavoris(boutique.boutique_id)
  const [proportion, setProportion] = useState<number>()
  const image = urlImage(produit.image_url, 400)
  const nom = nomLocalise(produit, i18n.language)
  const lien = `/produit/${produit.slug}`
  const promo = produit.en_promo === true
  const remise = promo ? pourcentageRemise(produit.prix_min, produit.prix_normal_min) : 0
  const favori = liste.includes(produit.id as string)
  const couleurs = [...new Map(variantes.filter((v) => v.couleur_id && v.couleur_hex).map((v) => [v.couleur_id as string, v])).values()]

  // Stock affiché seulement si la boutique l'autorise (stock_visible est alors renseigné).
  const stock = variantes.length && variantes.every((v) => v.stock_visible != null) ? variantes.reduce((n, v) => n + (v.stock_visible as number), 0) : null
  const repere = !produit.epuise && stock != null && stock > 0 && stock <= 3 ? { texte: t('produit.plus_que', { n: stock }), classe: 'text-promo' }
    : produit.epingle ? { texte: `★ ${t('produit.coup_de_coeur')}`, classe: 'text-amber-700' }
      : estRecent(produit.cree_le) ? { texte: t('produit.nouveau'), classe: 'text-succes' }
        : categorie ? { texte: categorie, classe: 'text-discret' } : null

  // Ajout direct seulement s'il n'y a rien à choisir ; sinon on ouvre la fiche produit.
  const ajouterRapide = () => {
    const [v] = variantes
    if (variantes.length !== 1 || v.epuisee) return void navigate(lien)
    ajouter({ varianteId: v.id as string, produitSlug: produit.slug as string, quantite: 1, libelleAr: libelleVariante(produit, v, 'ar'), libelleFr: libelleVariante(produit, v, 'fr'), prix: v.prix as number, image: v.image_url ?? produit.image_url })
  }

  return (
    <article className={`coin group overflow-hidden bg-surface ${STYLES[mise.styleCarte]}`}>
      <div className="relative">
        <Link to={lien} className="block">
          <div className="relative aspect-[3/4] overflow-hidden bg-bordure/40" style={proportion ? { aspectRatio: proportion } : undefined}>
            {image
              ? <img src={image} alt={nom} loading="lazy" decoding="async" className="h-full w-full object-cover transition duration-500 group-hover:scale-105"
                  onLoad={(e) => { const { naturalWidth: l, naturalHeight: h } = e.currentTarget; if (l && h) setProportion(Math.min(1, Math.max(0.68, l / h))) }} />
              : <span className="flex h-full items-center justify-center text-discret/50"><Sac className="h-10 w-10" /></span>}
            {produit.epuise && <span className="absolute inset-x-0 bottom-0 bg-black/60 py-1 text-center text-xs text-white">{t('produit.epuise')}</span>}
          </div>
        </Link>
        <button type="button" className={`rond absolute end-2 top-2 ${favori ? 'text-promo' : ''}`} aria-pressed={favori} aria-label={t(favori ? 'favoris.retirer' : 'favoris.ajouter')} onClick={() => basculer(produit.id as string)}>
          <Coeur plein={favori} className="h-4 w-4" />
        </button>
        {couleurs.length > 1 && !produit.epuise && (
          <span className="pointer-events-none absolute bottom-2 end-2 flex flex-col items-center gap-1 rounded-full bg-white/85 p-1 text-[10px] font-semibold text-neutral-900 shadow-sm backdrop-blur">
            {couleurs.slice(0, 3).map((v) => <span key={v.couleur_id} className="h-3.5 w-3.5 rounded-full ring-1 ring-black/10" style={{ backgroundColor: v.couleur_hex as string }} />)}
            {couleurs.length}
          </span>
        )}
      </div>
      <div className="p-2.5">
        <Link to={lien}><h3 className="truncate text-[13px] font-medium text-texte">{nom}</h3></Link>
        {repere && <p className={`mt-0.5 truncate text-[11px] font-semibold ${repere.classe}`}>{repere.texte}</p>}
        <div className="mt-1.5 flex items-end justify-between gap-1.5">
          <p className="flex min-w-0 flex-wrap items-baseline gap-x-1.5">
            <span className={`text-[15px] font-bold ${promo ? 'text-promo' : 'text-texte'}`}>{formaterMontant(produit.prix_min ?? 0, boutique.devise, i18n.language)}</span>
            {remise > 0 && <span dir="ltr" className="rounded bg-promo/10 px-1 text-[10px] font-bold text-promo">-{remise}%</span>}
            {promo && remise > 0 && produit.prix_normal_min != null && (
              <s className="text-[11px] text-discret">{formaterMontant(produit.prix_normal_min, boutique.devise, i18n.language)}</s>
            )}
          </p>
          <button type="button" className="flex h-8 w-10 shrink-0 items-center justify-center rounded-full bg-fond transition hover:bg-texte hover:text-surface active:scale-90 disabled:opacity-30"
            disabled={produit.epuise === true} aria-label={t('produit.ajouter')} onClick={ajouterRapide}>
            <Chariot className="h-4 w-4" />
          </button>
        </div>
      </div>
    </article>
  )
}

function abonnerTaille(prevenir: () => void) {
  window.addEventListener('resize', prevenir)
  return () => window.removeEventListener('resize', prevenir)
}

/** 2 colonnes sur mobile, 3 sur tablette, 4 ou 5 (réglage « grille » de la boutique) sur ordinateur. */
function useColonnes(grille: 2 | 3): number {
  return useSyncExternalStore(abonnerTaille, () => {
    if (window.matchMedia?.('(min-width: 1024px)').matches) return grille === 3 ? 5 : 4
    return window.matchMedia?.('(min-width: 640px)').matches ? 3 : 2
  })
}

/** Grille en cascade : les produits sont répartis à tour de rôle entre les colonnes (l'ordre reste lisible). */
export function GrilleProduits({ produits }: { produits: ProduitPublic[] }) {
  const { boutique, mise } = useBoutique()
  const { i18n } = useTranslation()
  const colonnes = useColonnes(mise.grille)
  const ids = produits.map((p) => p.id as string)
  const variantes = useQuery({ queryKey: ['variantes-cartes', ids], queryFn: () => chargerVariantes(ids), enabled: ids.length > 0, placeholderData: (avant) => avant })
  const categories = useQuery({ queryKey: ['categories', boutique.boutique_id], queryFn: () => chargerCategories(boutique.boutique_id) })
  const nomCategorie = (id: string | null) => {
    const c = categories.data?.find((x) => x.id === id)
    return c ? nomLocalise(c, i18n.language) : undefined
  }
  return (
    <div className="flex items-start gap-2 sm:gap-3">
      {Array.from({ length: colonnes }, (_, colonne) => (
        <div key={colonne} className="flex min-w-0 flex-1 flex-col gap-2 sm:gap-3">
          {produits.filter((_, i) => i % colonnes === colonne).map((p) => (
            <ProductCard key={p.id as string} produit={p} categorie={nomCategorie(p.categorie_id)} variantes={variantes.data?.filter((v) => v.produit_id === p.id)} />
          ))}
        </div>
      ))}
    </div>
  )
}
