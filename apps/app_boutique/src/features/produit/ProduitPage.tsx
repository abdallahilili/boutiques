import { useMemo, useRef, useState, type ReactNode } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { Chevron, Coeur, Sac } from '@/components/Icones'
import { lienWhatsapp } from '@/lib/checkout'
import { useFavoris } from '@/lib/favoris'
import { descriptionLocalisee, formaterMontant, nomLocalise, pourcentageRemise, titreLocalise, urlImage } from '@/lib/format'
import { QUANTITE_MAX } from '@/lib/panier'
import { supabase } from '@/lib/supabase'
import { DIMENSIONS, libelleVariante, nomDimension, type Dimension } from '@/lib/variante'
import { useBoutique } from '@/features/boutique/BoutiqueProvider'
import { chargerCategories, chargerProduit, chargerProduits, type VariantePublique } from '@/features/catalogue/api'
import { GrilleProduits } from '@/features/catalogue/ProductCard'
import { Seo } from '@/features/layout/Seo'
import { chargerPages } from '@/features/pages/api'
import { usePanier } from '@/features/panier/PanierProvider'

interface Option { id: string; libelle: string; hex?: string }

function options(variantes: VariantePublique[], dimension: Dimension, langue: string): Option[] {
  const vus = new Map<string, Option>()
  for (const v of variantes) {
    const id = v[`${dimension}_id`]
    if (id && !vus.has(id)) vus.set(id, { id, libelle: nomDimension(v, dimension, langue), hex: dimension === 'couleur' ? v.couleur_hex ?? undefined : undefined })
  }
  return [...vus.values()]
}

function Volet({ titre, children }: { titre: string; children: ReactNode }) {
  return (
    <details className="group border-b border-bordure">
      <summary className="flex cursor-pointer list-none items-center justify-between py-3 text-sm font-semibold">
        {titre}
        <span aria-hidden="true" className="group-open:hidden">+</span>
        <span aria-hidden="true" className="hidden group-open:inline">−</span>
      </summary>
      <div className="space-y-2 pb-4 text-sm text-discret">{children}</div>
    </details>
  )
}

/** La clé remet à zéro les choix, la photo et la quantité quand on passe à un autre produit. */
export function ProduitPage() {
  const { slug = '' } = useParams()
  return <FicheProduit key={slug} slug={slug} />
}

function FicheProduit({ slug }: { slug: string }) {
  const { t, i18n } = useTranslation()
  const navigate = useNavigate()
  const { boutique } = useBoutique()
  const { lignes, ajouter, changerQuantite } = usePanier()
  const { liste: favoris, basculer } = useFavoris(boutique.boutique_id)
  const langue = i18n.language === 'ar' ? 'ar' : 'fr'
  const [choix, setChoix] = useState<Partial<Record<Dimension, string>>>({})
  const [image, setImage] = useState(0)
  const [quantite, setQuantite] = useState(1)
  const [zoom, setZoom] = useState(false)
  const [ajoute, setAjoute] = useState(false)
  const toucher = useRef(0)

  const requete = useQuery({ queryKey: ['produit', boutique.boutique_id, slug], queryFn: () => chargerProduit(boutique.boutique_id, slug) })
  const categorieId = requete.data?.produit.categorie_id
  const similaires = useQuery({
    queryKey: ['similaires', boutique.boutique_id, categorieId, slug],
    enabled: !!categorieId,
    queryFn: async () => (await chargerProduits(boutique.boutique_id, { tri: 'defaut', categorieId: categorieId ?? undefined }, 0)).filter((p) => p.slug !== slug).slice(0, 8),
  })
  const categories = useQuery({ queryKey: ['categories', boutique.boutique_id], queryFn: () => chargerCategories(boutique.boutique_id) })
  const zones = useQuery({
    queryKey: ['zones', boutique.boutique_id],
    queryFn: async () => (await supabase.from('zones_livraison_publiques').select('*').eq('boutique_id', boutique.boutique_id)).data ?? [],
  })
  const pages = useQuery({ queryKey: ['pages', boutique.boutique_id], queryFn: () => chargerPages(boutique.boutique_id) })

  const variantes = useMemo(() => requete.data?.variantes ?? [], [requete.data])
  const dimensions = useMemo(() => DIMENSIONS.map((d) => ({ d, liste: options(variantes, d, langue) })).filter((x) => x.liste.length > 0), [variantes, langue])

  // Sélection d'office : la couleur de la première variante disponible (modèle et taille restent au choix
  // du client) et toute dimension à option unique.
  const effectif = useMemo(() => {
    const couleur = (variantes.find((v) => !v.epuisee) ?? variantes[0])?.couleur_id
    const r: Partial<Record<Dimension, string>> = { ...(couleur ? { couleur } : {}), ...choix }
    for (const { d, liste } of dimensions) if (liste.length === 1) r[d] = liste[0].id
    return r
  }, [choix, dimensions, variantes])
  const variante = variantes.find((v) => dimensions.every(({ d }) => v[`${d}_id`] === (effectif[d] ?? null)))

  if (requete.isLoading) return <p className="text-discret">{t('commun.chargement')}</p>
  if (!requete.data) return <p className="py-12 text-center text-discret">{t('produit.introuvable')}</p>
  const { produit, images } = requete.data
  const titre = nomLocalise(produit, i18n.language)
  const description = descriptionLocalisee(produit, i18n.language)
  const galerie = [...(variante?.image_url ? [variante.image_url] : []), ...images.map((i) => i.url as string)]
  const courante = Math.min(image, Math.max(galerie.length - 1, 0))
  const principale = galerie[courante]
  const tourner = (pas: number) => setImage((courante + pas + galerie.length) % galerie.length)
  const montant = (n: number) => formaterMontant(n, boutique.devise, i18n.language)
  const prix = variante ? (variante.prix as number) : (produit.prix_min as number)
  const prixNormal = variante ? (variante.prix_normal as number) : (produit.prix_normal_min as number)
  const enPromo = variante ? variante.en_promo === true : produit.en_promo === true
  const disponible = variante ? !variante.epuisee : false
  const maximum = Math.max(1, Math.min(QUANTITE_MAX, variante?.stock_visible ?? QUANTITE_MAX))
  const quantiteChoisie = Math.min(quantite, maximum)
  const categorie = categories.data?.find((c) => c.id === categorieId)
  const favori = favoris.includes(produit.id as string)
  const pagesLivraison = (pages.data ?? []).filter((p) => /livraison|retour|shipping|delivery|return/.test(p.slug as string))

  const lienProduit = `${window.location.origin}/produit/${slug}`
  const whatsapp = lienWhatsapp(boutique.whatsapp ?? boutique.telephone, `${t('produit.message_whatsapp', { produit: libelleVariante(produit, variante, langue) })}\n${lienProduit}`)

  const ajouterAuPanier = () => {
    if (!variante) return
    ajouter({ varianteId: variante.id as string, produitSlug: slug, quantite: quantiteChoisie, libelleAr: libelleVariante(produit, variante, 'ar'), libelleFr: libelleVariante(produit, variante, 'fr'), prix: variante.prix as number, image: principale ?? null })
    setAjoute(true)
    setTimeout(() => setAjoute(false), 2000)
  }
  // « Acheter maintenant » après « Ajouter au panier » ne doit pas doubler la quantité.
  const acheter = () => {
    const ligne = lignes.find((l) => l.varianteId === variante?.id)
    if (ligne) changerQuantite(ligne.varianteId, Math.max(ligne.quantite, quantiteChoisie))
    else ajouterAuPanier()
    void navigate('/commande')
  }
  const choisir = (d: Dimension, id: string) => {
    setChoix({ ...choix, [d]: id })
    setImage(0)
  }

  // Balayage de la photo au doigt (sens inversé en écriture de droite à gauche).
  const balayer = (dx: number) => {
    if (galerie.length > 1 && Math.abs(dx) > 40) tourner((dx < 0) === (langue === 'fr') ? 1 : -1)
  }
  const fleche = 'rond absolute top-1/2 -translate-y-1/2 max-md:hidden'
  const indisponible = !variante || !disponible

  return (
    <>
      <Seo titre={titre} description={description || undefined} image={produit.image_url}
        jsonLd={{
          '@context': 'https://schema.org', '@type': 'Product', name: titre, image: urlImage(produit.image_url, 1200), description,
          offers: { '@type': 'Offer', priceCurrency: boutique.devise, price: produit.prix_min, availability: produit.epuise ? 'https://schema.org/OutOfStock' : 'https://schema.org/InStock', url: lienProduit },
        }} />

      <nav aria-label="breadcrumb" className="mb-3 hidden flex-wrap gap-2 text-xs text-discret md:flex">
        <Link to="/catalogue" className="hover:underline">{t('nav.boutique')}</Link>
        {categorie && <><span aria-hidden="true">/</span><Link to={`/catalogue?categorie=${categorie.id}`} className="hover:underline">{nomLocalise(categorie, i18n.language)}</Link></>}
        <span aria-hidden="true">/</span><span aria-current="page">{titre}</span>
      </nav>

      <div className="grid grid-cols-1 gap-2 md:grid-cols-2 md:items-start md:gap-6">
        <div className="max-md:-mx-2 max-md:-mt-2 md:sticky md:top-32">
          <div className="relative overflow-hidden bg-surface md:coin"
            onTouchStart={(e) => { toucher.current = e.touches[0].clientX }} onTouchEnd={(e) => balayer(e.changedTouches[0].clientX - toucher.current)}>
            <button type="button" className="block aspect-[3/4] max-h-[75vh] w-full" disabled={!principale} onClick={() => setZoom(true)} aria-label={titre}>
              {principale
                ? <img src={urlImage(principale, 900)} alt={titre} className="h-full w-full object-contain" />
                : <span className="flex h-full items-center justify-center bg-bordure/40 text-discret/50"><Sac className="h-16 w-16" /></span>}
            </button>
            {galerie.length > 1 && (
              <>
                <button type="button" className={`${fleche} start-3`} aria-label={t('produit.precedente')} onClick={() => tourner(-1)}><Chevron className="h-4 w-4 rotate-180 rtl:rotate-0" /></button>
                <button type="button" className={`${fleche} end-3`} aria-label={t('produit.suivante')} onClick={() => tourner(1)}><Chevron className="h-4 w-4 rtl:rotate-180" /></button>
                <span dir="ltr" className="absolute bottom-3 end-3 rounded-full bg-black/55 px-2.5 py-0.5 text-xs text-white">{courante + 1}/{galerie.length}</span>
              </>
            )}
          </div>
          {galerie.length > 1 && (
            <div className="sans-barre flex gap-2 overflow-x-auto p-2 md:px-0">
              {galerie.map((g, i) => (
                <button key={g + i} type="button" onClick={() => setImage(i)} aria-label={`${titre} ${i + 1}`} aria-pressed={i === courante} className={`h-16 w-14 shrink-0 overflow-hidden rounded-lg border-2 bg-surface ${i === courante ? 'border-texte' : 'border-transparent'}`}>
                  <img src={urlImage(g, 120)} alt="" loading="lazy" className="h-full w-full object-cover" />
                </button>
              ))}
            </div>
          )}
        </div>

        <div className="space-y-2">
          <section className="coin bg-surface p-4">
            <p className="flex flex-wrap items-baseline gap-x-2">
              <span className={`text-2xl font-bold ${enPromo ? 'text-promo' : ''}`}>{montant(prix ?? 0)}</span>
              {enPromo && pourcentageRemise(prix, prixNormal) > 0 && <span dir="ltr" className="rounded bg-promo/10 px-1.5 text-xs font-bold text-promo">-{pourcentageRemise(prix, prixNormal)}%</span>}
              {enPromo && <s className="text-sm text-discret">{montant(prixNormal ?? 0)}</s>}
            </p>
            <h1 className="mt-1 text-base font-medium leading-snug md:text-xl">{titre}</h1>
            {variante && (
              <p className={`mt-1 text-xs font-semibold ${disponible ? 'text-succes' : 'text-danger'}`}>
                {disponible ? (variante.stock_visible != null ? t('produit.stock_restant', { n: variante.stock_visible }) : t('produit.en_stock')) : t('produit.epuise')}
              </p>
            )}
          </section>

          <section className="coin space-y-4 bg-surface p-4">
            {dimensions.map(({ d, liste }) => (
              <div key={d}>
                <p className="mb-2 text-sm font-semibold">{t(`produit.${d}`)}{effectif[d] && <span className="font-normal text-discret"> : {liste.find((o) => o.id === effectif[d])?.libelle}</span>}</p>
                <div className="flex flex-wrap gap-2">
                  {liste.map((o) => {
                    const selectionne = effectif[d] === o.id
                    return d === 'couleur' ? (
                      <button key={o.id} type="button" title={o.libelle} aria-label={o.libelle} aria-pressed={selectionne} onClick={() => choisir(d, o.id)}
                        className={`h-9 w-9 rounded-full border-2 p-0.5 ${selectionne ? 'border-texte' : 'border-bordure'}`}>
                        <span className="block h-full w-full rounded-full ring-1 ring-black/10" style={{ backgroundColor: o.hex }} />
                      </button>
                    ) : (
                      <button key={o.id} type="button" aria-pressed={selectionne} onClick={() => choisir(d, o.id)}
                        className={`puce min-w-12 ${selectionne ? 'puce-active' : ''}`}>{o.libelle}</button>
                    )
                  })}
                </div>
              </div>
            ))}
            {!variante && dimensions.length > 0 && (
              <p className="text-sm text-discret">{t(dimensions.every(({ d }) => effectif[d]) ? 'produit.indisponible_combinaison' : 'produit.choisir')}</p>
            )}
            <div className="flex items-center justify-between gap-3">
              <p className="text-sm font-semibold">{t('produit.quantite')}</p>
              <div className="inline-flex items-center rounded-full bg-fond text-sm">
                <button type="button" className="h-9 w-10 disabled:opacity-30" aria-label="−" disabled={quantiteChoisie <= 1} onClick={() => setQuantite(quantiteChoisie - 1)}>−</button>
                <span className="w-8 text-center font-semibold" aria-live="polite">{quantiteChoisie}</span>
                <button type="button" className="h-9 w-10 disabled:opacity-30" aria-label="+" disabled={quantiteChoisie >= maximum} onClick={() => setQuantite(quantiteChoisie + 1)}>+</button>
              </div>
            </div>
          </section>

          {/* Mobile : barre fixe en bas de l'écran ; ordinateur : sous les options. */}
          <div className="fixed inset-x-0 bottom-0 z-40 flex items-center gap-2 border-t border-bordure bg-surface p-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] md:static md:border-0 md:bg-transparent md:p-0">
            <button type="button" className={`rond h-12 w-12 border border-bordure ${favori ? 'text-promo' : ''}`} aria-pressed={favori}
              aria-label={t(favori ? 'favoris.retirer' : 'favoris.ajouter')} onClick={() => basculer(produit.id as string)}>
              <Coeur plein={favori} />
            </button>
            <button type="button" className="btn btn-primaire btn-large flex-1" disabled={indisponible} onClick={ajouterAuPanier}>{ajoute ? t('produit.ajoute') : t('produit.ajouter')}</button>
            <button type="button" className="btn btn-contour btn-large flex-1" disabled={indisponible} onClick={acheter}>{t('produit.acheter')}</button>
          </div>
          {whatsapp && <a className="btn btn-large coin w-full border-0" href={whatsapp} target="_blank" rel="noreferrer">{t('produit.whatsapp')}</a>}

          <section className="coin bg-surface px-4 [&>details:last-child]:border-0">
            {description && (
              <p className="whitespace-pre-line border-b border-bordure py-3 text-sm leading-relaxed text-discret">{description}</p>
            )}
            <Volet titre={t('produit.details')}>
              {categorie && <p>{t('produit.categorie')} : {nomLocalise(categorie, i18n.language)}</p>}
              {dimensions.map(({ d, liste }) => <p key={d}>{t(`produit.${d}`)} : {liste.map((o) => o.libelle).join(', ')}</p>)}
            </Volet>
            <Volet titre={t('produit.livraison_retours')}>
              {boutique.livraison_active && zones.data?.map((z) => (
                <p key={z.id as string} className="flex justify-between gap-3"><span>{nomLocalise(z, i18n.language)}</span><span>{montant(Number(z.frais ?? 0))}</span></p>
              ))}
              <p>{t('produit.frais_commande')}</p>
              {pagesLivraison.map((p) => <p key={p.id as string}><Link className="underline underline-offset-4" to={`/page/${p.slug}`}>{titreLocalise(p, i18n.language)}</Link></p>)}
            </Volet>
          </section>
        </div>
      </div>

      {(similaires.data?.length ?? 0) > 0 && (
        <section className="mt-6">
          <div className="mb-2 flex items-baseline justify-between gap-3 px-1">
            <h2 className="text-lg font-bold">{t('produit.similaires')}</h2>
            <Link to={`/catalogue?categorie=${categorieId}`} className="shrink-0 text-xs font-semibold text-discret">{t('commun.voir_plus')} <Chevron className="inline h-3 w-3 rtl:rotate-180" /></Link>
          </div>
          <GrilleProduits produits={similaires.data ?? []} />
        </section>
      )}

      {zoom && principale && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 p-4" onClick={() => setZoom(false)} role="dialog" aria-modal="true" aria-label={titre}>
          <img src={urlImage(principale, 1600)} alt={titre} className="max-h-full max-w-full object-contain" />
        </div>
      )}
    </>
  )
}
