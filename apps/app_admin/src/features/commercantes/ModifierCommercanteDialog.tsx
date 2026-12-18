import { useState, type FormEvent } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useTranslation } from 'react-i18next'
import { supabase } from '@/lib/supabase'
import { ErreurFonction, invoquerFonction } from '@/lib/fonctions'
import { nomLocalise } from '@/lib/format'
import { useAuth } from '@/features/auth/AuthProvider'
import { Dialog } from '@/components/Dialog'
import { Champ, MessageErreur } from '@/components/ui'
import type { Tables } from '@/types/database'

type Commercante = Tables<'commercantes'>
type Boutique = Pick<Tables<'boutiques'>, 'id' | 'nom_ar' | 'nom_fr' | 'slug' | 'type_activite' | 'telephone' | 'whatsapp' | 'adresse' | 'ville'>
type Domaine = Pick<Tables<'domaines_boutique'>, 'boutique_id' | 'sous_domaine' | 'domaine_personnalise'>

type Valeurs = Record<string, string>

export interface NouveauxIdentifiants {
  telephone: string
  code: string
  lien: string
}

const ERREURS_CONNUES = [
  'telephone_deja_utilise', 'telephone_invalide', 'whatsapp_invalide', 'email_invalide', 'code_invalide', 'nom_requis',
  'reserve_super_admin', 'sous_domaine_invalide', 'sous_domaine_deja_utilise', 'domaine_invalide', 'domaine_deja_utilise',
  'domaine_personnalise_hors_plan', 'valeur_deja_utilisee', 'reseau',
]

function valeursCompte(c: Commercante): Valeurs {
  return {
    telephone: c.telephone, code: '', nom_ar: c.nom_ar ?? '', nom_fr: c.nom_fr ?? '', whatsapp: c.whatsapp ?? '',
    email: c.email ?? '', ville: c.ville ?? '', notes: c.notes ?? '',
  }
}

function valeursBoutique(b: Boutique, d: Domaine | undefined): Valeurs {
  return {
    nom_ar: b.nom_ar ?? '', nom_fr: b.nom_fr ?? '', type_activite: b.type_activite ?? '', telephone: b.telephone ?? '',
    whatsapp: b.whatsapp ?? '', adresse: b.adresse ?? '', ville: b.ville ?? '',
    sous_domaine: d?.sous_domaine ?? b.slug, domaine_personnalise: d?.domaine_personnalise ?? '',
  }
}

/** Champs dont la saisie diffère de la valeur chargée : seuls ceux-là sont envoyés. */
function differences(initiales: Valeurs, saisies: Valeurs): Valeurs {
  return Object.fromEntries(Object.entries(saisies).filter(([cle, v]) => v.trim() !== initiales[cle].trim()))
}

function Formulaire({ commercante, boutiques, domaines, onFermer, onFini }: {
  commercante: Commercante
  boutiques: Boutique[]
  domaines: Domaine[]
  onFermer: () => void
  onFini: (identifiants: NouveauxIdentifiants | null) => void
}) {
  const { t, i18n } = useTranslation()
  const { role } = useAuth()
  const queryClient = useQueryClient()
  // Valeurs de départ figées à l'ouverture : un rafraîchissement en arrière-plan n'écrase pas la saisie.
  const [initiales] = useState(() => ({
    compte: valeursCompte(commercante),
    boutiques: Object.fromEntries(boutiques.map((b) => [b.id, valeursBoutique(b, domaines.find((d) => d.boutique_id === b.id))])),
  }))
  const [saisie, setSaisie] = useState(initiales)

  const majCompte = (cle: string) => (e: { target: { value: string } }) =>
    setSaisie((s) => ({ ...s, compte: { ...s.compte, [cle]: e.target.value } }))
  const majBoutique = (id: string, cle: string) => (e: { target: { value: string } }) =>
    setSaisie((s) => ({ ...s, boutiques: { ...s.boutiques, [id]: { ...s.boutiques[id], [cle]: e.target.value } } }))

  const compte = differences(initiales.compte, saisie.compte)
  const boutiquesModifiees = Object.entries(saisie.boutiques)
    .map(([id, v]) => ({ id, ...differences(initiales.boutiques[id], v) }))
    .filter((b) => Object.keys(b).length > 1)
  const rien = Object.keys(compte).length === 0 && boutiquesModifiees.length === 0

  const enregistrement = useMutation({
    mutationFn: () => invoquerFonction<{ telephone: string; code: string | null; lien_whatsapp: string | null }>('admin-update-merchant', {
      commercante_id: commercante.id, compte, boutiques: boutiquesModifiees,
    }),
    onSuccess: (r) => {
      for (const cle of ['commercantes', 'boutiques', 'domaines_boutique']) void queryClient.invalidateQueries({ queryKey: [cle] })
      onFini(r.code && r.lien_whatsapp ? { telephone: r.telephone, code: r.code, lien: r.lien_whatsapp } : null)
    },
  })

  function soumettre(e: FormEvent) {
    e.preventDefault()
    enregistrement.mutate()
  }

  const erreur = enregistrement.error
  const messageErreur = !erreur ? null
    : erreur instanceof ErreurFonction && ERREURS_CONNUES.includes(erreur.code) ? t(`modification.erreurs.${erreur.code}`) : t('commun.erreur')

  return (
    <form onSubmit={soumettre} className="space-y-5">
      <fieldset className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <legend className="mb-2 font-semibold">{t('modification.connexion')}</legend>
        <Champ etiquette={t('commun.telephone')}>
          <input className="input" dir="ltr" required disabled={role !== 'super_admin'} value={saisie.compte.telephone} onChange={majCompte('telephone')} />
        </Champ>
        <Champ etiquette={t('modification.code')}>
          <input className="input" dir="ltr" inputMode="numeric" maxLength={4} pattern="[0-9]{4}" autoComplete="off"
            placeholder={t('modification.code_inchange')} value={saisie.compte.code} onChange={majCompte('code')} />
        </Champ>
        {role !== 'super_admin' && <p className="text-xs text-discret sm:col-span-2">{t('modification.erreurs.reserve_super_admin')}</p>}
        {compte.telephone !== undefined && (
          <p role="status" className="rounded-lg bg-alerte/15 p-3 text-xs sm:col-span-2">{t('modification.avertissement_telephone')}</p>
        )}
      </fieldset>

      <fieldset className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <legend className="mb-2 font-semibold">{t('modification.contact')}</legend>
        <Champ etiquette={t('commun.nom_ar')}><input className="input" value={saisie.compte.nom_ar} onChange={majCompte('nom_ar')} /></Champ>
        <Champ etiquette={t('commun.nom_fr')}><input className="input" value={saisie.compte.nom_fr} onChange={majCompte('nom_fr')} /></Champ>
        <Champ etiquette={t('commercantes.whatsapp')}><input className="input" dir="ltr" value={saisie.compte.whatsapp} onChange={majCompte('whatsapp')} /></Champ>
        <Champ etiquette={t('modification.email')}><input className="input" dir="ltr" type="email" value={saisie.compte.email} onChange={majCompte('email')} /></Champ>
        <Champ etiquette={t('commun.ville')}><input className="input" value={saisie.compte.ville} onChange={majCompte('ville')} /></Champ>
        <Champ etiquette={t('commun.notes')}><input className="input" value={saisie.compte.notes} onChange={majCompte('notes')} /></Champ>
      </fieldset>

      {boutiques.map((b) => {
        const v = saisie.boutiques[b.id]
        if (!v) return null
        const maj = (cle: string) => majBoutique(b.id, cle)
        return (
          <fieldset key={b.id} className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <legend className="mb-2 font-semibold">{t('commun.boutique')} : {nomLocalise(b, i18n.language)}</legend>
            <Champ etiquette={t('commercantes.boutique_nom_ar')}><input className="input" value={v.nom_ar} onChange={maj('nom_ar')} /></Champ>
            <Champ etiquette={t('commercantes.boutique_nom_fr')}><input className="input" value={v.nom_fr} onChange={maj('nom_fr')} /></Champ>
            <Champ etiquette={t('modification.boutique_telephone')}><input className="input" dir="ltr" value={v.telephone} onChange={maj('telephone')} /></Champ>
            <Champ etiquette={t('modification.boutique_whatsapp')}><input className="input" dir="ltr" value={v.whatsapp} onChange={maj('whatsapp')} /></Champ>
            <Champ etiquette={t('commercantes.type_activite')}><input className="input" value={v.type_activite} onChange={maj('type_activite')} /></Champ>
            <Champ etiquette={t('modification.boutique_ville')}><input className="input" value={v.ville} onChange={maj('ville')} /></Champ>
            <div className="sm:col-span-2">
              <Champ etiquette={t('modification.adresse')}><input className="input" value={v.adresse} onChange={maj('adresse')} /></Champ>
            </div>
            <Champ etiquette={t('sites.sous_domaine')}><input className="input" dir="ltr" required value={v.sous_domaine} onChange={maj('sous_domaine')} /></Champ>
            <Champ etiquette={t('sites.domaine_personnalise')}><input className="input" dir="ltr" placeholder="exemple.com" value={v.domaine_personnalise} onChange={maj('domaine_personnalise')} /></Champ>
            {v.sous_domaine.trim() !== initiales.boutiques[b.id].sous_domaine && (
              <p role="status" className="rounded-lg bg-alerte/15 p-3 text-xs sm:col-span-2">{t('sites.alerte_sous_domaine')}</p>
            )}
            {v.domaine_personnalise.trim() !== initiales.boutiques[b.id].domaine_personnalise && v.domaine_personnalise.trim() !== '' && (
              <p role="status" className="rounded-lg bg-alerte/15 p-3 text-xs sm:col-span-2">{t('modification.avertissement_domaine')}</p>
            )}
          </fieldset>
        )
      })}

      {messageErreur && <p role="alert" className="text-sm text-danger">{messageErreur}</p>}
      <div className="flex justify-end gap-2">
        <button type="button" className="btn" onClick={onFermer}>{t('commun.annuler')}</button>
        <button className="btn btn-primaire" disabled={rien || enregistrement.isPending}>{t('commun.enregistrer')}</button>
      </div>
    </form>
  )
}

/** Modification complète d'une commerçante : connexion, contact, boutiques et noms de domaine. */
export function ModifierCommercanteDialog({ commercante, onFermer, onFini }: {
  commercante: Commercante
  onFermer: () => void
  onFini: (identifiants: NouveauxIdentifiants | null) => void
}) {
  const { t, i18n } = useTranslation()
  const donnees = useQuery({
    queryKey: ['boutiques', 'edition', commercante.id],
    gcTime: 0,
    queryFn: async () => {
      const boutiques = await supabase.from('boutiques')
        .select('id, nom_ar, nom_fr, slug, type_activite, telephone, whatsapp, adresse, ville')
        .eq('commercante_id', commercante.id).order('cree_le')
      if (boutiques.error) throw new Error(boutiques.error.message)
      const ids = boutiques.data.map((b) => b.id)
      if (!ids.length) return { boutiques: boutiques.data, domaines: [] }
      const domaines = await supabase.from('domaines_boutique')
        .select('boutique_id, sous_domaine, domaine_personnalise').in('boutique_id', ids).eq('principal', true)
      if (domaines.error) throw new Error(domaines.error.message)
      return { boutiques: boutiques.data, domaines: domaines.data }
    },
  })

  return (
    <Dialog titre={`${t('commun.modifier')} — ${nomLocalise(commercante, i18n.language)}`} onFermer={onFermer}>
      <MessageErreur erreur={donnees.error} />
      {donnees.isPending && <p className="text-sm text-discret">{t('commun.chargement')}</p>}
      {donnees.data && (
        <Formulaire commercante={commercante} boutiques={donnees.data.boutiques} domaines={donnees.data.domaines} onFermer={onFermer} onFini={onFini} />
      )}
    </Dialog>
  )
}
