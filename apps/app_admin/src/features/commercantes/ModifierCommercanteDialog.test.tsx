import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import i18n from '@/i18n'
import { ErreurFonction } from '@/lib/fonctions'
import type { Tables } from '@/types/database'
import { ModifierCommercanteDialog } from './ModifierCommercanteDialog'

const invoquer = vi.fn()
let role = 'super_admin'

vi.mock('@/lib/fonctions', async (original) => ({
  ...(await original<typeof import('@/lib/fonctions')>()),
  invoquerFonction: (nom: string, corps: unknown) => invoquer(nom, corps),
}))
vi.mock('@/features/auth/AuthProvider', () => ({ useAuth: () => ({ role }) }))
vi.mock('@/lib/supabase', () => {
  const lignes: Record<string, unknown[]> = {
    boutiques: [{ id: 'b1', nom_ar: null, nom_fr: 'Poisson', slug: 'poisson', type_activite: null, telephone: null, whatsapp: null, adresse: null, ville: null }],
    domaines_boutique: [{ boutique_id: 'b1', sous_domaine: 'poisson', domaine_personnalise: null }],
  }
  const requete = (table: string) => {
    const q = {
      select: () => q,
      eq: () => q,
      in: () => q,
      order: () => q,
      then: (ok: (r: unknown) => unknown) => Promise.resolve({ data: lignes[table], error: null }).then(ok),
    }
    return q
  }
  return { supabase: { from: requete } }
})

const commercante = {
  id: 'c1', utilisateur_id: 'u1', nom_ar: 'مريم', nom_fr: 'Mariem', telephone: '22244112233',
  whatsapp: '22244112233', email: null, ville: 'Nouakchott', notes: null,
} as unknown as Tables<'commercantes'>

async function afficher() {
  const onFini = vi.fn()
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { mutations: { retry: false }, queries: { retry: false } } })}>
      <ModifierCommercanteDialog commercante={commercante} onFermer={vi.fn()} onFini={onFini} />
    </QueryClientProvider>,
  )
  await screen.findByLabelText('Sous-domaine')
  return onFini
}
const saisir = (etiquette: string, value: string) => fireEvent.change(screen.getByLabelText(etiquette), { target: { value } })
const enregistrer = () => fireEvent.click(screen.getByRole('button', { name: 'Enregistrer' }))

describe('ModifierCommercanteDialog', () => {
  beforeEach(async () => {
    invoquer.mockReset().mockResolvedValue({ telephone: '22244112233', code: null, lien_whatsapp: null })
    role = 'super_admin'
    await i18n.changeLanguage('fr')
  })
  afterEach(cleanup)

  it('préremplit les valeurs actuelles et ne propose rien à enregistrer', async () => {
    await afficher()
    expect(screen.getByLabelText<HTMLInputElement>('Téléphone').value).toBe('22244112233')
    expect(screen.getByLabelText<HTMLInputElement>('Sous-domaine').value).toBe('poisson')
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Enregistrer' }).disabled).toBe(true)
  })

  it('n’envoie que les champs modifiés', async () => {
    const onFini = await afficher()
    saisir('Ville', 'Nouadhibou')
    saisir('Sous-domaine', 'poisson-frais')
    enregistrer()
    await waitFor(() => expect(onFini).toHaveBeenCalledWith(null))
    expect(invoquer).toHaveBeenCalledWith('admin-update-merchant', {
      commercante_id: 'c1',
      compte: { ville: 'Nouadhibou' },
      boutiques: [{ id: 'b1', sous_domaine: 'poisson-frais' }],
    })
  })

  it('avertit au changement de numéro et remonte les nouveaux identifiants', async () => {
    invoquer.mockResolvedValue({ telephone: '22233445566', code: '4821', lien_whatsapp: 'https://wa.me/22233445566' })
    const onFini = await afficher()
    saisir('Téléphone', '33445566')
    expect(screen.getByRole('status').textContent).toContain("l'ancien ne marchera plus")
    enregistrer()
    await waitFor(() => expect(onFini).toHaveBeenCalledWith({ telephone: '22233445566', code: '4821', lien: 'https://wa.me/22233445566' }))
  })

  it('affiche le message métier renvoyé par le serveur et reste ouverte', async () => {
    invoquer.mockRejectedValue(new ErreurFonction('sous_domaine_deja_utilise', 409))
    const onFini = await afficher()
    saisir('Sous-domaine', 'voiles')
    enregistrer()
    expect((await screen.findByRole('alert')).textContent).toBe('Ce sous-domaine est déjà pris par une autre boutique')
    expect(onFini).not.toHaveBeenCalled()
  })

  it('verrouille le numéro de connexion pour le support', async () => {
    role = 'support'
    await afficher()
    expect(screen.getByLabelText<HTMLInputElement>('Téléphone').disabled).toBe(true)
  })
})
