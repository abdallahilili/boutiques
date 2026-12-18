import { useState, type FormEvent } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useTranslation } from 'react-i18next'
import { supabase } from '@/lib/supabase'
import { nomLocalise } from '@/lib/format'
import type { BoutiqueResume } from '@/lib/useBoutiques'
import { Dialog } from '@/components/Dialog'
import { MessageErreur } from '@/components/ui'
import type { Enums } from '@/types/database'

type ModeGestion = Enums<'mode_gestion_boutique'>

const MODES: ModeGestion[] = ['pos', 'commande']

/** Changement du type des boutiques d'une commerçante (caisse avec stock ↔ vente sur commande). */
export function ChangerTypeDialog({ titre, boutiques, onFermer }: { titre: string; boutiques: BoutiqueResume[]; onFermer: () => void }) {
  const { t, i18n } = useTranslation()
  const queryClient = useQueryClient()
  const [choix, setChoix] = useState<Record<string, ModeGestion>>({})
  const modeDe = (b: BoutiqueResume) => choix[b.id] ?? b.mode_gestion
  const modifiees = boutiques.filter((b) => modeDe(b) !== b.mode_gestion)

  const enregistrement = useMutation({
    mutationFn: async () => {
      for (const b of modifiees) {
        // `single` : une mise à jour écartée par la RLS ne renvoie aucune ligne et doit être signalée.
        const { error } = await supabase.from('boutiques').update({ mode_gestion: modeDe(b) }).eq('id', b.id).select('id').single()
        if (error) throw new Error(error.message)
      }
    },
    onSuccess: onFermer,
    onSettled: () => void queryClient.invalidateQueries({ queryKey: ['boutiques'] }),
  })

  function soumettre(e: FormEvent) {
    e.preventDefault()
    enregistrement.mutate()
  }

  return (
    <Dialog titre={titre} onFermer={onFermer}>
      <form onSubmit={soumettre} className="space-y-4">
        {boutiques.map((b) => (
          <fieldset key={b.id}>
            <legend className="etiquette">{nomLocalise(b, i18n.language)} <span dir="ltr">({b.slug})</span></legend>
            <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
              {MODES.map((mode) => (
                <label key={mode} className={`flex cursor-pointer gap-2 rounded-lg border p-3 ${modeDe(b) === mode ? 'border-primaire' : ''}`}>
                  <input type="radio" name={`mode_gestion_${b.id}`} className="mt-1" value={mode} checked={modeDe(b) === mode}
                    disabled={enregistrement.isPending} onChange={() => setChoix((c) => ({ ...c, [b.id]: mode }))} />
                  <span>
                    <span className="block text-sm font-semibold">{t(`mode_gestion.${mode}`)}</span>
                    <span className="block text-xs text-discret">{t(`mode_gestion.${mode}_aide`)}</span>
                  </span>
                </label>
              ))}
            </div>
            {modeDe(b) !== b.mode_gestion && (
              <p role="status" className="mt-2 rounded-lg bg-alerte/15 p-3 text-xs">{t(`mode_gestion.avertissement_${modeDe(b)}`)}</p>
            )}
          </fieldset>
        ))}
        <MessageErreur erreur={enregistrement.error} />
        <div className="flex justify-end gap-2">
          <button type="button" className="btn" onClick={onFermer}>{t('commun.annuler')}</button>
          <button className="btn btn-primaire" disabled={modifiees.length === 0 || enregistrement.isPending}>{t('commun.enregistrer')}</button>
        </div>
      </form>
    </Dialog>
  )
}
