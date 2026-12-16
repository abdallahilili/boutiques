-- Choisir un mode de paiement par défaut retire l'ancien dans la même transaction,
-- avant le contrôle de l'index unique modes_paiement_un_defaut_idx.
create or replace function prive.trg_mode_paiement_defaut_unique()
returns trigger
language plpgsql
as $$
begin
  update public.modes_paiement set par_defaut = false
  where boutique_id = new.boutique_id and id <> new.id and par_defaut;
  return new;
end;
$$;

create trigger mode_paiement_defaut_unique before insert or update of par_defaut on public.modes_paiement
  for each row when (new.par_defaut)
  execute function prive.trg_mode_paiement_defaut_unique();
