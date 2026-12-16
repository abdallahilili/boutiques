import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { supabase } from '@/lib/supabase'
import { useFavoris } from '@/lib/favoris'
import { useBoutique } from '@/features/boutique/BoutiqueProvider'
import type { ProduitPublic } from '@/features/catalogue/api'
import { GrilleProduits } from '@/features/catalogue/ProductCard'
import { Seo } from '@/features/layout/Seo'

export function FavorisPage() {
  const { t } = useTranslation()
  const { boutique } = useBoutique()
  const { liste } = useFavoris(boutique.boutique_id)
  const produits = useQuery({
    queryKey: ['favoris', boutique.boutique_id, liste],
    enabled: liste.length > 0,
    placeholderData: (avant) => avant,
    queryFn: async () => {
      const { data, error } = await supabase.from('produits_publics').select('*').eq('boutique_id', boutique.boutique_id).in('id', liste)
      if (error) throw new Error(error.message)
      return data as ProduitPublic[]
    },
  })
  const visibles = (produits.data ?? []).filter((p) => liste.includes(p.id as string))

  return (
    <>
      <Seo titre={t('favoris.titre')} noindex />
      <h1 className="mb-6 text-3xl">{t('favoris.titre')}</h1>
      {produits.isLoading && <p className="text-discret">{t('commun.chargement')}</p>}
      {produits.error && <p role="alert" className="text-danger">{t('commun.erreur')}</p>}
      {(liste.length === 0 || (produits.isSuccess && visibles.length === 0)) ? (
        <div className="py-12 text-center">
          <p className="mb-4 text-discret">{t('favoris.vide')}</p>
          <Link className="btn btn-primaire" to="/catalogue">{t('panier.continuer')}</Link>
        </div>
      ) : <GrilleProduits produits={visibles} />}
    </>
  )
}
