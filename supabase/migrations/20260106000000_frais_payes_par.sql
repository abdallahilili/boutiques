-- =============================================================================
-- Qui paie la livraison, et qui paie les autres frais, d'une commande « sur commande » ?
-- Deux choix indépendants : la cliente peut payer la livraison pendant que la boutique paie les frais, ou l'inverse.
--   'client'   : payé par le client. Figure sur le reçu (ajouté à son total) mais ne compte pas dans le résultat.
--   'boutique' : payé par la boutique. Figure sur le reçu comme offert et se déduit du bénéfice.
-- Les ventes déjà saisies restent à la charge de la boutique : leur bénéfice ne change pas.
-- La livraison et les frais sont portés par la première ligne de la commande (voir 20260105000000).
-- =============================================================================

alter table public.operations_vente
  add column livraison_payee_par text not null default 'boutique' check (livraison_payee_par in ('client', 'boutique')),
  add column frais_payes_par text not null default 'boutique' check (frais_payes_par in ('client', 'boutique'));

-- Mêmes fonctions que celles de 20260105000000, avec les deux payeurs en plus.
-- Dans `donnees` : livraison_payee_par? et frais_payes_par? ('client' | 'boutique', 'boutique' par défaut).

create or replace function public.enregistrer_operation_vente(p_donnees jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_boutique uuid := (p_donnees ->> 'boutique_id')::uuid;
  v_id uuid := (p_donnees ->> 'id')::uuid;
  v_utilisateur uuid;
  v_existante public.operations_vente;
  v_quantite numeric := (p_donnees ->> 'quantite')::numeric;
  v_achat numeric := (p_donnees ->> 'prix_achat')::numeric;
  v_vente numeric := (p_donnees ->> 'prix_vente')::numeric;
  v_livraison numeric := coalesce((p_donnees ->> 'livraison')::numeric, 0);
  v_cout numeric := coalesce((p_donnees ->> 'cout')::numeric, 0);
  v_type_cout uuid := nullif(p_donnees ->> 'type_cout_id', '')::uuid;
  v_commande uuid := nullif(p_donnees ->> 'commande_id', '')::uuid;
  -- Sans précision (ancienne version de l'application) : à la charge de la boutique, comme avant.
  v_payeur_livraison text := coalesce(nullif(p_donnees ->> 'livraison_payee_par', ''), 'boutique');
  v_payeur_frais text := coalesce(nullif(p_donnees ->> 'frais_payes_par', ''), 'boutique');
  v_date date := coalesce((p_donnees ->> 'date_operation')::date, current_date);
  v_article uuid;
  v_article_id uuid := nullif(p_donnees #>> '{article,id}', '')::uuid;
  v_article_nom text := nullif(btrim(p_donnees #>> '{article,nom}'), '');
  v_client uuid;
  v_client_id uuid := nullif(p_donnees #>> '{client,id}', '')::uuid;
  v_client_nom text := nullif(btrim(p_donnees #>> '{client,nom}'), '');
  v_telephone text := nullif(btrim(p_donnees #>> '{client,telephone}'), '');
  -- Comparaison sur les seuls chiffres, indicatif compris (« 22 45 10 03 » = « +222 22451003 »).
  v_chiffres text;
begin
  v_utilisateur := prive.exiger_permission(v_boutique, 'pos.vendre');
  if v_id is null then
    raise exception 'identifiant_requis' using errcode = 'P0001';
  end if;

  -- Deux appareils qui saisissent en même temps la même nouvelle cliente ne créent qu'une fiche.
  perform pg_advisory_xact_lock(hashtextextended('operations_vente:' || v_boutique::text, 0));

  select * into v_existante from public.operations_vente o where o.id = v_id;
  if found then
    if v_existante.boutique_id <> v_boutique
       or (v_existante.utilisateur_id is distinct from v_utilisateur and not prive.a_permission(v_boutique, 'couts.voir')) then
      raise exception 'acces_refuse' using errcode = '42501';
    end if;
    if v_existante.supprime_le is not null then
      return jsonb_build_object('id', v_id, 'supprimee', true);
    end if;
  end if;

  perform prive.exiger_active(v_boutique);
  if not exists (select 1 from public.boutiques b where b.id = v_boutique and b.mode_gestion = 'commande') then
    raise exception 'mode_gestion_invalide: cette boutique fonctionne avec caisse et stock' using errcode = 'P0001';
  end if;
  if v_quantite is null or v_quantite <= 0 then
    raise exception 'parametres_invalides: quantite' using errcode = 'P0001';
  end if;
  if v_achat is null or v_achat < 0 or v_vente is null or v_vente < 0 then
    raise exception 'parametres_invalides: prix' using errcode = 'P0001';
  end if;
  if v_livraison < 0 or v_cout < 0 or v_payeur_livraison not in ('client', 'boutique') or v_payeur_frais not in ('client', 'boutique') then
    raise exception 'parametres_invalides: frais' using errcode = 'P0001';
  end if;
  if v_type_cout is not null
     and not exists (select 1 from public.types_couts t where t.id = v_type_cout and t.boutique_id = v_boutique) then
    -- Type de frais supprimé entre la saisie hors ligne et l'envoi : la vente passe, sans type.
    v_type_cout := null;
  end if;

  -- Article
  if v_article_id is not null then
    select a.id into v_article from public.articles_vente a where a.id = v_article_id and a.boutique_id = v_boutique;
  end if;
  if v_article is null then
    if v_article_nom is null then
      raise exception 'parametres_invalides: article' using errcode = 'P0001';
    end if;
    select a.id into v_article from public.articles_vente a
    where a.boutique_id = v_boutique and lower(v_article_nom) in (lower(btrim(a.nom_ar)), lower(btrim(a.nom_fr)))
    order by a.actif desc, a.cree_le limit 1;
  end if;
  if v_article is null then
    insert into public.articles_vente (id, boutique_id, nom_ar, nom_fr, cree_par)
    values (
      case when v_article_id is null or exists (select 1 from public.articles_vente a where a.id = v_article_id) then gen_random_uuid() else v_article_id end,
      v_boutique,
      case when v_article_nom ~ '[؀-ۿ]' then v_article_nom end,
      case when v_article_nom !~ '[؀-ۿ]' then v_article_nom end,
      v_utilisateur)
    returning id into v_article;
  end if;

  -- Cliente (facultative)
  if v_client_id is not null then
    select c.id into v_client from public.clients c where c.id = v_client_id and c.boutique_id = v_boutique;
  end if;
  if v_client is null and v_telephone is not null and v_telephone ~ '[0-9]' then
    v_chiffres := prive.normaliser_telephone(v_telephone);
    select c.id into v_client from public.clients c
    where c.boutique_id = v_boutique and c.supprime_le is null
      and c.telephone ~ '[0-9]' and prive.normaliser_telephone(c.telephone) = v_chiffres
    order by c.cree_le limit 1;
  end if;
  if v_client is null and v_telephone is null and v_client_nom is not null then
    select c.id into v_client from public.clients c
    where c.boutique_id = v_boutique and c.supprime_le is null
      and lower(v_client_nom) in (lower(btrim(c.nom_ar)), lower(btrim(c.nom_fr)))
    order by c.cree_le limit 1;
  end if;
  if v_client is null and coalesce(v_client_nom, v_telephone) is not null then
    insert into public.clients (id, boutique_id, nom_ar, nom_fr, telephone, cree_par)
    values (
      case when v_client_id is null or exists (select 1 from public.clients c where c.id = v_client_id) then gen_random_uuid() else v_client_id end,
      v_boutique,
      case when v_client_nom ~ '[؀-ۿ]' then v_client_nom end,
      -- Sans nom, le numéro sert de nom (la fiche en exige un).
      case when v_client_nom is null then v_telephone when v_client_nom !~ '[؀-ۿ]' then v_client_nom end,
      v_telephone, v_utilisateur)
    returning id into v_client;
  end if;

  if v_existante.id is null then
    insert into public.operations_vente (id, boutique_id, commande_id, client_id, article_id, type_cout_id, date_operation,
                                         quantite, prix_achat, prix_vente, livraison, cout, livraison_payee_par, frais_payes_par, utilisateur_id)
    values (v_id, v_boutique, v_commande, v_client, v_article, v_type_cout, v_date, v_quantite, v_achat, v_vente, v_livraison, v_cout, v_payeur_livraison, v_payeur_frais, v_utilisateur);
    update public.articles_vente set prix_achat = v_achat, prix_vente = v_vente where id = v_article;
  else
    update public.operations_vente
    set commande_id = coalesce(v_commande, commande_id), client_id = v_client, article_id = v_article, type_cout_id = v_type_cout, date_operation = v_date,
        quantite = v_quantite, prix_achat = v_achat, prix_vente = v_vente, livraison = v_livraison, cout = v_cout,
        livraison_payee_par = v_payeur_livraison, frais_payes_par = v_payeur_frais
    where id = v_id;
  end if;

  return jsonb_build_object('id', v_id, 'client_id', v_client, 'article_id', v_article, 'supprimee', false);
end;
$$;

create or replace function public.liste_operations_vente(p_boutique uuid)
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', o.id, 'commande_id', o.commande_id, 'date_operation', o.date_operation, 'cree_le', o.cree_le,
           'quantite', o.quantite, 'prix_achat', o.prix_achat, 'prix_vente', o.prix_vente,
           'livraison', o.livraison, 'cout', o.cout, 'livraison_payee_par', o.livraison_payee_par, 'frais_payes_par', o.frais_payes_par, 'type_cout_id', o.type_cout_id,
           'client_id', o.client_id, 'client_nom_ar', c.nom_ar, 'client_nom_fr', c.nom_fr, 'client_telephone', c.telephone,
           'article_id', o.article_id, 'article_nom_ar', a.nom_ar, 'article_nom_fr', a.nom_fr, 'unite', a.unite
         ) order by o.date_operation desc, o.cree_le desc), '[]'::jsonb)
  from public.operations_vente o
  left join public.clients c on c.boutique_id = o.boutique_id and c.id = o.client_id
  left join public.articles_vente a on a.boutique_id = o.boutique_id and a.id = o.article_id
  where o.boutique_id = p_boutique and o.supprime_le is null;
$$;

do $$
declare
  f text;
begin
  foreach f in array array['enregistrer_operation_vente(jsonb)', 'liste_operations_vente(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end;
$$;
