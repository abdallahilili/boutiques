import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { iconeCategorie } from '@/lib/icones'
import { nomLocalise, urlImage } from '@/lib/format'
import { useBoutique } from '@/features/boutique/BoutiqueProvider'
import { chargerCategories } from './api'

/** Catégories principales en pastilles rondes qui défilent ; la catégorie active se désélectionne d'un toucher. */
export function BandeCategories({ active, titre }: { active?: string; titre?: string }) {
  const { boutique } = useBoutique()
  const { i18n } = useTranslation()
  const categories = useQuery({ queryKey: ['categories', boutique.boutique_id], queryFn: () => chargerCategories(boutique.boutique_id) })
  const racines = categories.data?.filter((c) => !c.parent_id) ?? []
  if (!racines.length) return null
  return (
    <nav aria-label={titre} className="sans-barre flex justify-start gap-3 overflow-x-auto px-0.5 py-1 md:justify-center-safe md:gap-6">
      {racines.map((c) => {
        const nom = nomLocalise(c, i18n.language)
        const choisie = active === c.id
        return (
          <Link key={c.id as string} to={choisie ? '/catalogue' : `/catalogue?categorie=${c.id}`} aria-current={choisie || undefined}
            className="group flex w-[4.5rem] shrink-0 flex-col items-center gap-1.5 text-center md:w-24">
            <span className={`flex h-16 w-16 items-center justify-center overflow-hidden rounded-full bg-surface p-0.5 md:h-20 md:w-20 ${choisie ? 'ring-2 ring-texte' : 'ring-1 ring-bordure'}`}>
              {c.image_url
                ? <img src={urlImage(c.image_url, 160, 'shop-assets')} alt="" loading="lazy" className="h-full w-full rounded-full object-cover transition group-hover:scale-110" />
                : <span aria-hidden="true" className="text-3xl">{iconeCategorie(c.icone as string | null) || nom.charAt(0)}</span>}
            </span>
            <span className={`line-clamp-2 text-[11px] leading-tight ${choisie ? 'font-bold' : ''}`}>{nom}</span>
          </Link>
        )
      })}
    </nav>
  )
}
