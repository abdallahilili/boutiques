import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import i18n from '@/i18n'
import type { BoutiqueResume } from '@/lib/useBoutiques'
import { ChangerTypeDialog } from './ChangerTypeDialog'

const appels: { valeurs: unknown; id: string }[] = []
let erreur: { message: string } | null = null

vi.mock('@/lib/supabase', () => ({
  supabase: {
    from: () => ({
      update: (valeurs: unknown) => ({
        eq: (_colonne: string, id: string) => ({
          select: () => ({
            single: async () => {
              appels.push({ valeurs, id })
              return { error: erreur }
            },
          }),
        }),
      }),
    }),
  },
}))

const boutique = (id: string, mode: BoutiqueResume['mode_gestion']): BoutiqueResume => ({
  id, mode_gestion: mode, nom_ar: null, nom_fr: id, slug: id, statut: 'actif', devise: 'MRU', commercante_id: 'c1', code_boutique: 'X',
})

function afficher(boutiques: BoutiqueResume[]) {
  const onFermer = vi.fn()
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { mutations: { retry: false } } })}>
      <ChangerTypeDialog titre="Type" boutiques={boutiques} onFermer={onFermer} />
    </QueryClientProvider>,
  )
  return onFermer
}

describe('ChangerTypeDialog', () => {
  beforeEach(async () => {
    appels.length = 0
    erreur = null
    await i18n.changeLanguage('fr')
  })
  afterEach(cleanup)

  it('préselectionne le type actuel et ne propose rien à enregistrer', () => {
    afficher([boutique('poisson', 'pos')])
    expect(screen.getByRole<HTMLInputElement>('radio', { name: /Caisse avec stock/ }).checked).toBe(true)
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Enregistrer' }).disabled).toBe(true)
  })

  it('avertit puis enregistre le nouveau type', async () => {
    const onFermer = afficher([boutique('poisson', 'pos')])
    fireEvent.click(screen.getByRole('radio', { name: /Vente sur commande/ }))
    expect(screen.getByRole('status').textContent).toContain('boutique en ligne')
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(onFermer).toHaveBeenCalled())
    expect(appels).toEqual([{ valeurs: { mode_gestion: 'commande' }, id: 'poisson' }])
  })

  it('ne modifie que les boutiques dont le type a changé', async () => {
    const onFermer = afficher([boutique('une', 'pos'), boutique('deux', 'commande')])
    fireEvent.click(screen.getAllByRole('radio', { name: /Caisse avec stock/ })[1])
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    await waitFor(() => expect(onFermer).toHaveBeenCalled())
    expect(appels).toEqual([{ valeurs: { mode_gestion: 'pos' }, id: 'deux' }])
  })

  it('reste ouverte et affiche l’erreur si la base refuse', async () => {
    erreur = { message: 'acces_refuse' }
    const onFermer = afficher([boutique('poisson', 'pos')])
    fireEvent.click(screen.getByRole('radio', { name: /Vente sur commande/ }))
    fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))
    expect((await screen.findByRole('alert')).textContent).toContain('acces_refuse')
    expect(onFermer).not.toHaveBeenCalled()
  })
})
