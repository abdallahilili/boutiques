/** Icônes au trait (héritent de la couleur du texte). */
function Icone({ d, className = 'h-5 w-5', plein = false }: { d: string; className?: string; plein?: boolean }) {
  return (
    <svg viewBox="0 0 24 24" className={className} fill={plein ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d={d} />
    </svg>
  )
}

type Props = { className?: string; plein?: boolean }

export const Loupe = (p: Props) => <Icone {...p} d="M10.5 18a7.5 7.5 0 1 1 0-15 7.5 7.5 0 0 1 0 15Zm5.3-2.2L21 21" />
export const Sac = (p: Props) => <Icone {...p} d="M5 8h14l1 13H4L5 8Zm4 0V6a3 3 0 0 1 6 0v2" />
export const Coeur = (p: Props) => <Icone {...p} d="M12 20S3.5 15 3.5 9a4.5 4.5 0 0 1 8.5-2 4.5 4.5 0 0 1 8.5 2c0 6-8.5 11-8.5 11Z" />
export const Chariot = (p: Props) => <Icone {...p} d="M3 4h2.5l2.2 11h10.5L21 7H6.2M9.5 20h.01M17 20h.01" />
export const Menu = (p: Props) => <Icone {...p} d="M4 7h16M4 12h16M4 17h16" />
export const Chevron = (p: Props) => <Icone {...p} d="m9 5 7 7-7 7" />
export const Personne = (p: Props) => <Icone {...p} d="M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Zm-8 9a8 8 0 0 1 16 0" />
export const Reglages = (p: Props) => <Icone {...p} d="M4 6h10m4 0h2M4 12h2m4 0h10M4 18h12m4 0h0M16 4v4M8 10v4M18 16v4" />
