import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { Chariot, Chevron, Coeur, Menu, Personne } from '@/components/Icones'
import { changerLangue } from '@/i18n'
import { useFavoris } from '@/lib/favoris'
import { nomLocalise, titreLocalise, urlImage } from '@/lib/format'
import { useBoutique } from '@/features/boutique/BoutiqueProvider'
import { BarreRecherche } from '@/features/catalogue/BarreRecherche'
import { usePanier } from '@/features/panier/PanierProvider'
import { chargerPages } from '@/features/pages/api'
import { Seo } from './Seo'

const LIENS = [['/', 'nav.accueil'], ['/catalogue', 'nav.boutique'], ['/favoris', 'nav.favoris'], ['/suivi', 'nav.suivi'], ['/compte', 'nav.compte']] as const

function Compteur({ n }: { n: number }) {
  if (!n) return null
  return <span className="absolute -end-1.5 -top-1.5 min-w-4 rounded-full bg-promo px-1 text-center text-[10px] font-bold leading-4 text-white">{n}</span>
}

/** En-tête façon application (retour, menu, recherche, favoris, panier), pied de page et langue. */
export function Layout() {
  const { t, i18n } = useTranslation()
  const { boutique, langues } = useBoutique()
  const { articles } = usePanier()
  const { liste: favoris } = useFavoris(boutique.boutique_id)
  const { pathname, search } = useLocation()
  const navigate = useNavigate()
  // Le menu mobile reste ouvert uniquement sur la page où il a été ouvert.
  const [menuSur, setMenuSur] = useState<string | null>(null)
  const menu = menuSur === pathname
  const logo = urlImage(boutique.logo_url, 160, 'shop-assets')
  const nom = nomLocalise(boutique, i18n.language)
  const autre = i18n.language === 'ar' ? 'fr' : 'ar'
  const pages = useQuery({ queryKey: ['pages', boutique.boutique_id], queryFn: () => chargerPages(boutique.boutique_id) })
  // Arrivée directe sur une page : « retour » mène à l'accueil.
  const retour = () => void ((window.history.state as { idx?: number } | null)?.idx ? navigate(-1) : navigate('/'))

  const liens = (classe: string) => (
    <>
      {LIENS.map(([to, cle]) => (
        <NavLink key={to} to={to} end={to === '/'} className={({ isActive }) => `${classe} ${isActive ? 'font-bold' : 'text-discret hover:text-texte'}`}>{t(cle)}</NavLink>
      ))}
      {langues.length > 1 && (
        <button type="button" className={`${classe} text-discret hover:text-texte`} onClick={() => void changerLangue(autre)} aria-label={t('commun.langue')}>
          {autre === 'ar' ? 'العربية' : 'Français'}
        </button>
      )}
    </>
  )

  const avatar = logo
    ? <img src={logo} alt="" className="h-9 w-9 rounded-full object-cover" />
    : <span className="flex h-9 w-9 items-center justify-center rounded-full bg-texte text-sm font-bold text-surface">{nom.charAt(0)}</span>

  return (
    <div className="flex min-h-screen flex-col">
      <Seo />
      <header className="sticky top-0 z-30 border-b border-bordure bg-surface">
        <div className="mx-auto flex max-w-7xl items-center gap-2.5 px-3 py-2.5 md:gap-6 lg:px-6">
          {pathname !== '/' && (
            <button type="button" className="md:hidden" onClick={retour} aria-label={t('commun.retour')}><Chevron className="h-5 w-5 rotate-180 rtl:rotate-0" /></button>
          )}
          <Link to="/" className={`items-center gap-2 text-lg font-bold md:flex ${pathname === '/' ? 'flex' : 'hidden'}`} aria-label={nom}>
            {avatar}<span className="hidden md:inline">{nom}</span>
          </Link>
          <button type="button" className="md:hidden" aria-label={t('nav.menu')} aria-expanded={menu} onClick={() => setMenuSur(menu ? null : pathname)}><Menu /></button>
          <div className="flex min-w-0 flex-1 justify-center">
            <div className="flex w-full max-w-2xl">
              <BarreRecherche key={pathname + search} initial={pathname === '/catalogue' ? new URLSearchParams(search).get('q') ?? '' : ''} />
            </div>
          </div>
          <div className="flex items-center gap-3.5">
            <Link to="/compte" className="hidden md:block" aria-label={t('nav.compte')}><Personne className="h-6 w-6" /></Link>
            <Link to="/favoris" className="relative" aria-label={`${t('nav.favoris')} (${favoris.length})`}><Coeur className="h-6 w-6" /><Compteur n={favoris.length} /></Link>
            <Link to="/panier" className="relative" aria-label={`${t('nav.panier')} (${articles})`}><Chariot className="h-6 w-6" /><Compteur n={articles} /></Link>
          </div>
        </div>
        <nav className="mx-auto hidden max-w-7xl items-center justify-center gap-8 pb-2.5 text-sm md:flex">{liens('')}</nav>
        {menu && <nav className="flex flex-col items-start border-t border-bordure px-4 py-2 md:hidden">{liens('py-2')}</nav>}
      </header>
      <main className="mx-auto w-full max-w-7xl flex-1 p-2 sm:p-3 lg:px-6"><Outlet /></main>
      {/* Sur une fiche produit, la barre d'achat fixe (mobile) ne doit pas cacher le pied de page. */}
      <footer className={`mt-8 border-t border-bordure bg-surface text-sm ${pathname.startsWith('/produit/') ? 'max-md:pb-24' : ''}`}>
        <div className="mx-auto flex max-w-7xl flex-col items-center gap-3 px-4 py-6 text-center sm:flex-row sm:flex-wrap sm:gap-x-8 sm:text-start lg:px-6">
          <Link to="/" className="text-base font-bold">{nom}</Link>
          <nav className="flex flex-wrap justify-center gap-x-6 gap-y-1">
            {pages.data?.map((p) => <Link key={p.id as string} to={`/page/${p.slug}`} className="hover:underline">{titreLocalise(p, i18n.language)}</Link>)}
            <Link to="/suivi" className="hover:underline">{t('nav.suivi')}</Link>
          </nav>
          <p className="text-discret sm:ms-auto">
            {boutique.adresse}{boutique.adresse && boutique.telephone ? ' · ' : ''}{boutique.telephone && <span dir="ltr">{boutique.telephone}</span>}
          </p>
        </div>
      </footer>
    </div>
  )
}
