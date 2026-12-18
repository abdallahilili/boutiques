-- =============================================================================
-- Boutiques « vente sur commande » (sans stock ni caisse) : la vendeuse saisit chaque ligne vendue avec
-- son prix d'achat, son prix de vente, la livraison et les frais directs, comme dans la feuille Excel
-- docs/مبيعات السمك.xlsx.
--   bénéfice d'une ligne = quantité × (prix de vente − prix d'achat) − livraison − frais
--   bénéfice net         = somme des bénéfices − dépenses de la période (table `depenses`, déjà existante)
-- =============================================================================

create type public.mode_gestion_boutique as enum ('pos', 'commande');

alter table public.boutiques
  add column mode_gestion public.mode_gestion_boutique not null default 'pos';

-- Le type de boutique est choisi par l'éditeur : même protection que le sous-domaine et le statut.
create or replace function prive.trg_proteger_boutique()
returns trigger
language plpgsql
as $$
begin
  if not (prive.est_service() or prive.est_admin_plateforme()) then
    if new.slug is distinct from old.slug
       or new.statut is distinct from old.statut
       or new.commercante_id is distinct from old.commercante_id
       or new.code_boutique is distinct from old.code_boutique
       or new.mode_gestion is distinct from old.mode_gestion then
      raise exception 'colonne_protegee: slug, statut, commercante, code et type de boutique sont réservés à l''éditeur'
        using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Référentiels : ce qui est vendu (nom, unité, derniers prix) et les types de frais directs.
-- ---------------------------------------------------------------------------
create table public.articles_vente (
  id uuid primary key default gen_random_uuid(),
  boutique_id uuid not null references public.boutiques (id) on delete cascade,
  nom_ar text,
  nom_fr text,
  unite text,
  -- Prix proposés à la saisie : mis à jour à chaque nouvelle opération.
  prix_achat numeric(14, 2) check (prix_achat >= 0),
  prix_vente numeric(14, 2) check (prix_vente >= 0),
  actif boolean not null default true,
  cree_par uuid references public.profils (id),
  cree_le timestamptz not null default now(),
  modifie_le timestamptz not null default now(),
  unique (boutique_id, id),
  constraint articles_vente_nom_requis check (coalesce(nom_ar, nom_fr) is not null)
);
select prive.attacher_modifie_le('public.articles_vente');
select prive.creer_politiques_boutique('public.articles_vente', 'referentiels.lire', 'referentiels.ecrire');

create table public.types_couts (
  id uuid primary key default gen_random_uuid(),
  boutique_id uuid not null references public.boutiques (id) on delete cascade,
  nom_ar text,
  nom_fr text,
  ordre integer not null default 0,
  actif boolean not null default true,
  cree_par uuid references public.profils (id),
  cree_le timestamptz not null default now(),
  modifie_le timestamptz not null default now(),
  unique (boutique_id, id),
  constraint types_couts_nom_requis check (coalesce(nom_ar, nom_fr) is not null)
);
select prive.attacher_modifie_le('public.types_couts');
select prive.creer_politiques_boutique('public.types_couts', 'referentiels.lire', 'referentiels.ecrire');

-- ---------------------------------------------------------------------------
-- Opérations de vente : une ligne = une ligne de la feuille Excel. Les totaux ne sont pas stockés.
-- ---------------------------------------------------------------------------
create table public.operations_vente (
  id uuid primary key default gen_random_uuid(),
  boutique_id uuid not null references public.boutiques (id) on delete cascade,
  client_id uuid,
  article_id uuid not null,
  type_cout_id uuid,
  date_operation date not null default current_date,
  quantite numeric(14, 3) not null check (quantite > 0),
  prix_achat numeric(14, 2) not null check (prix_achat >= 0),
  prix_vente numeric(14, 2) not null check (prix_vente >= 0),
  livraison numeric(14, 2) not null default 0 check (livraison >= 0),
  cout numeric(14, 2) not null default 0 check (cout >= 0),
  utilisateur_id uuid references public.profils (id),
  cree_le timestamptz not null default now(),
  modifie_le timestamptz not null default now(),
  -- Suppression logique : le rejeu hors ligne d'une création ne fait pas réapparaître une ligne supprimée.
  supprime_le timestamptz,
  foreign key (boutique_id, client_id) references public.clients (boutique_id, id),
  foreign key (boutique_id, article_id) references public.articles_vente (boutique_id, id),
  foreign key (boutique_id, type_cout_id) references public.types_couts (boutique_id, id)
);
create index operations_vente_date_idx on public.operations_vente (boutique_id, date_operation desc);
create index operations_vente_client_idx on public.operations_vente (boutique_id, client_id);
select prive.attacher_modifie_le('public.operations_vente');

-- Écritures par RPC uniquement. Lecture : tout avec « couts.voir » (propriétaire, manager) ;
-- une vendeuse ne voit que ses propres saisies (elle ne découvre pas les marges de la boutique).
alter table public.operations_vente enable row level security;
revoke insert, update, delete on public.operations_vente from anon, authenticated;
create policy lecture_operations_vente on public.operations_vente for select to authenticated
  using (
    boutique_id = any ((select prive.boutiques_avec_permission('couts.voir'))::uuid[])
    or (utilisateur_id = (select auth.uid()) and boutique_id = any ((select prive.boutiques_avec_permission('pos.vendre'))::uuid[]))
  );

-- ---------------------------------------------------------------------------
-- Frais et dépenses de départ d'une boutique « sur commande » (ceux de la feuille Excel, modifiables).
-- ---------------------------------------------------------------------------
create or replace function prive.initialiser_vente_commande(p_boutique uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.types_couts (boutique_id, nom_ar, nom_fr, ordre)
  select p_boutique, v.ar, v.fr, v.ordre
  from (values
    ('توصيل', 'Livraison', 1),
    ('ثلج', 'Glace', 2),
    ('أكياس', 'Sachets', 3),
    ('تنظيف السمك', 'Nettoyage du poisson', 4),
    ('أخرى', 'Autres', 5)
  ) as v (ar, fr, ordre)
  where not exists (select 1 from public.types_couts t where t.boutique_id = p_boutique);

  insert into public.categories_depenses (boutique_id, nom_ar, nom_fr)
  select p_boutique, v.ar, v.fr
  from (values
    ('الكاس (الصناديق)', 'Caisses (boîtes)'),
    ('الثلج', 'Glace'),
    ('الأكياس', 'Sachets'),
    ('النقل', 'Transport'),
    ('الاعلانات (مارك)', 'Publicité'),
    ('الهاتف والإنترنت', 'Téléphone et internet'),
    ('أخرى', 'Autres')
  ) as v (ar, fr)
  where not exists (
    select 1 from public.categories_depenses c where c.boutique_id = p_boutique and c.nom_fr = v.fr
  );
end;
$$;

create or replace function prive.trg_boutique_vente_commande()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform prive.initialiser_vente_commande(new.id);
  return null;
end;
$$;
create trigger vente_commande after update of mode_gestion on public.boutiques
  for each row when (new.mode_gestion = 'commande' and old.mode_gestion <> 'commande')
  execute function prive.trg_boutique_vente_commande();

-- Création par l'éditeur : + type de boutique (`boutique.mode_gestion`, « pos » par défaut).
create or replace function public.creer_commercante_avec_boutique(p_donnees jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_utilisateur uuid := (p_donnees ->> 'utilisateur_id')::uuid;
  v_commercante uuid;
  v_boutique uuid;
  v_slug text;
  v_mode public.mode_gestion_boutique := coalesce(nullif(p_donnees #>> '{boutique,mode_gestion}', ''), 'pos')::public.mode_gestion_boutique;
begin
  insert into public.profils (id, nom_ar, nom_fr, telephone, email, langue)
  values (
    v_utilisateur, p_donnees ->> 'nom_ar', p_donnees ->> 'nom_fr', p_donnees ->> 'telephone',
    p_donnees ->> 'email', coalesce(p_donnees ->> 'langue', 'ar')
  );

  insert into public.commercantes (utilisateur_id, nom_ar, nom_fr, telephone, whatsapp, email, ville, notes, cree_par)
  values (
    v_utilisateur, p_donnees ->> 'nom_ar', p_donnees ->> 'nom_fr', p_donnees ->> 'telephone',
    coalesce(p_donnees ->> 'whatsapp', p_donnees ->> 'telephone'), p_donnees ->> 'email',
    p_donnees ->> 'ville', p_donnees ->> 'notes', (p_donnees ->> 'cree_par')::uuid
  )
  returning id into v_commercante;

  v_slug := prive.slug_disponible(coalesce(
    nullif(p_donnees #>> '{boutique,slug}', ''),
    p_donnees #>> '{boutique,nom_fr}',
    p_donnees #>> '{boutique,nom_ar}'
  ));

  v_boutique := public.creer_boutique_avec_defauts(
    v_commercante,
    p_donnees #>> '{boutique,nom_ar}',
    p_donnees #>> '{boutique,nom_fr}',
    v_slug,
    p_donnees #>> '{boutique,type_activite}',
    p_donnees ->> 'telephone',
    coalesce(p_donnees #>> '{boutique,devise}', 'MRU')
  );

  if v_mode = 'commande' then
    -- Les dépenses types d'une boutique à caisse (loyer, salaires…) sont remplacées par celles de la feuille.
    delete from public.categories_depenses where boutique_id = v_boutique;
    update public.boutiques set mode_gestion = v_mode where id = v_boutique;
  end if;

  return jsonb_build_object('commercante_id', v_commercante, 'boutique_id', v_boutique, 'slug', v_slug);
end;
$$;
revoke all on function public.creer_commercante_avec_boutique(jsonb) from public, anon, authenticated;
grant execute on function public.creer_commercante_avec_boutique(jsonb) to service_role;

-- ---------------------------------------------------------------------------
-- Saisie d'une opération (création ou modification), idempotente par identifiant d'appareil.
-- La cliente et l'article sont retrouvés ou créés ici :
--   cliente : par identifiant, sinon par téléphone, sinon (sans téléphone) par nom ;
--   article : par identifiant, sinon par nom.
-- donnees : { id, boutique_id, date_operation?, quantite, prix_achat, prix_vente, livraison?, cout?, type_cout_id?,
--             client?: { id?, nom?, telephone? }, article: { id?, nom } }
-- ---------------------------------------------------------------------------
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
  if v_livraison < 0 or v_cout < 0 then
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
    insert into public.operations_vente (id, boutique_id, client_id, article_id, type_cout_id, date_operation,
                                         quantite, prix_achat, prix_vente, livraison, cout, utilisateur_id)
    values (v_id, v_boutique, v_client, v_article, v_type_cout, v_date, v_quantite, v_achat, v_vente, v_livraison, v_cout, v_utilisateur);
    update public.articles_vente set prix_achat = v_achat, prix_vente = v_vente where id = v_article;
  else
    update public.operations_vente
    set client_id = v_client, article_id = v_article, type_cout_id = v_type_cout, date_operation = v_date,
        quantite = v_quantite, prix_achat = v_achat, prix_vente = v_vente, livraison = v_livraison, cout = v_cout
    where id = v_id;
  end if;

  return jsonb_build_object('id', v_id, 'client_id', v_client, 'article_id', v_article, 'supprimee', false);
end;
$$;

-- donnees : { id, boutique_id }. Rejouable : une opération déjà supprimée ou jamais arrivée ne produit pas d'erreur.
create or replace function public.supprimer_operation_vente(p_donnees jsonb)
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
begin
  v_utilisateur := prive.exiger_permission(v_boutique, 'pos.vendre');
  select * into v_existante from public.operations_vente o where o.id = v_id for update;
  if not found then
    return jsonb_build_object('id', v_id, 'supprimee', false);
  end if;
  if v_existante.boutique_id <> v_boutique
     or (v_existante.utilisateur_id is distinct from v_utilisateur and not prive.a_permission(v_boutique, 'couts.voir')) then
    raise exception 'acces_refuse' using errcode = '42501';
  end if;
  if v_existante.supprime_le is null then
    perform prive.exiger_active(v_boutique);
    update public.operations_vente set supprime_le = now() where id = v_id;
  end if;
  return jsonb_build_object('id', v_id, 'supprimee', true);
end;
$$;

-- Opérations visibles par l'appelant (SECURITY INVOKER : la RLS s'applique), avec les noms à afficher.
-- Une seule valeur jsonb : pas de plafond de lignes PostgREST.
create or replace function public.liste_operations_vente(p_boutique uuid)
returns jsonb
language sql
stable
security invoker
set search_path = public
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', o.id, 'date_operation', o.date_operation, 'cree_le', o.cree_le,
           'quantite', o.quantite, 'prix_achat', o.prix_achat, 'prix_vente', o.prix_vente,
           'livraison', o.livraison, 'cout', o.cout, 'type_cout_id', o.type_cout_id,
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
  foreach f in array array['enregistrer_operation_vente(jsonb)', 'supprimer_operation_vente(jsonb)', 'liste_operations_vente(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end;
$$;
