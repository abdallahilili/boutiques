import { useEffect, useState, type FormEvent } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, useLocation, useNavigate } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { Loupe } from '@/components/Icones'
import { formaterMontant, nomLocalise, urlImage } from '@/lib/format'
import { useBoutique } from '@/features/boutique/BoutiqueProvider'
import { suggestions } from './api'

function useDebounce<T>(valeur: T, delai = 250): T {
  const [v, setV] = useState(valeur)
  useEffect(() => {
    const id = setTimeout(() => setV(valeur), delai)
    return () => clearTimeout(id)
  }, [valeur, delai])
  return v
}

/** Recherche de l'en-tête : propositions pendant la saisie, résultats dans le catalogue à la validation. */
export function BarreRecherche({ initial }: { initial: string }) {
  const { t, i18n } = useTranslation()
  const { boutique } = useBoutique()
  const { pathname, search } = useLocation()
  const navigate = useNavigate()
  const [saisie, setSaisie] = useState(initial)
  const [ouvert, setOuvert] = useState(false)
  const differee = useDebounce(saisie)
  const propositions = useQuery({
    queryKey: ['suggestions', boutique.boutique_id, differee],
    queryFn: () => suggestions(boutique.boutique_id, differee),
    enabled: ouvert && differee.trim().length >= 2,
  })

  const valider = (e: FormEvent) => {
    e.preventDefault()
    // Depuis le catalogue, les filtres déjà choisis sont conservés.
    const params = new URLSearchParams(pathname === '/catalogue' ? search : '')
    if (saisie.trim()) params.set('q', saisie.trim())
    else params.delete('q')
    setOuvert(false)
    void navigate({ pathname: '/catalogue', search: params.toString() })
  }

  return (
    <form role="search" onSubmit={valider} className="relative min-w-0 flex-1"
      onBlur={(e) => { if (!e.currentTarget.contains(e.relatedTarget)) setOuvert(false) }}>
      <div className="flex h-10 items-center rounded-full border-[1.5px] border-texte bg-surface ps-4 pe-[3px]">
        <input type="search" className="min-w-0 flex-1 bg-transparent text-sm outline-none" placeholder={t('commun.rechercher')} aria-label={t('nav.recherche')}
          value={saisie} onFocus={() => setOuvert(true)} onChange={(e) => { setSaisie(e.target.value); setOuvert(true) }} />
        <button type="submit" className="flex h-8 w-11 shrink-0 items-center justify-center rounded-full bg-texte text-surface" aria-label={t('nav.recherche')}><Loupe className="h-4 w-4" /></button>
      </div>
      {ouvert && saisie.trim().length >= 2 && (propositions.data?.length ?? 0) > 0 && (
        <ul className="coin absolute inset-x-0 top-12 z-40 overflow-hidden bg-surface shadow-xl ring-1 ring-black/5">
          {propositions.data?.map((p) => (
            <li key={p.id as string}>
              <Link className="flex items-center gap-3 px-3 py-2 text-sm hover:bg-fond" to={`/produit/${p.slug}`} onClick={() => setOuvert(false)}>
                <span className="h-10 w-10 shrink-0 overflow-hidden rounded-lg bg-fond">
                  {p.image_url && <img src={urlImage(p.image_url, 80)} alt="" className="h-full w-full object-cover" />}
                </span>
                <span className="min-w-0 flex-1 truncate">{nomLocalise(p, i18n.language)}</span>
                <strong className="shrink-0">{formaterMontant(p.prix_min ?? 0, boutique.devise, i18n.language)}</strong>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </form>
  )
}
