import { describe, expect, it } from 'vitest'
import { urlBoutique } from './urlBoutique'

const domaine = { sous_domaine: 'elegance', domaine_personnalise: null, statut_dns: 'non_configure' as const }

describe('urlBoutique', () => {
  it('utilise le sous-domaine de la plateforme', () => {
    expect(urlBoutique(domaine, 'plateforme.com')).toBe('https://elegance.plateforme.com')
    expect(urlBoutique(domaine, 'localhost')).toBe('http://elegance.localhost:5174')
  })

  it('préfère le domaine personnalisé, seulement une fois vérifié', () => {
    const perso = { ...domaine, domaine_personnalise: 'elegance.mr' }
    expect(urlBoutique({ ...perso, statut_dns: 'verifie' }, 'plateforme.com')).toBe('https://elegance.mr')
    expect(urlBoutique({ ...perso, statut_dns: 'en_attente' }, 'plateforme.com')).toBe('https://elegance.plateforme.com')
  })
})
