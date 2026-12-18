-- Livraison et autres frais : chacun payé par le client ou par la boutique.
begin;
create extension if not exists pgtap with schema extensions;
select plan(11);

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'owner@test.local');
select set_config('t.a', public.creer_commercante_avec_boutique(jsonb_build_object(
  'utilisateur_id', 'a0000000-0000-0000-0000-00000000000a', 'nom_fr', 'Poissons', 'telephone', '22236000001',
  'boutique', jsonb_build_object('nom_fr', 'Poissons', 'mode_gestion', 'commande'))) ->> 'boutique_id', true);
insert into public.plans (id, code, nom_ar, nom_fr, limites) values ('f0000000-0000-0000-0000-000000000001', 'test_illimite', 'اختبار', 'Test', '{}'::jsonb);
update public.abonnements set plan_id = 'f0000000-0000-0000-0000-000000000001';

create function pg_temp.ligne(p_id text, p_payeur text, p_payeur_frais text default null, p_livraison numeric default 1500, p_cout numeric default 200)
returns jsonb language sql as $$
  select public.enregistrer_operation_vente(jsonb_strip_nulls(jsonb_build_object(
    'id', p_id, 'boutique_id', current_setting('t.a'), 'article', jsonb_build_object('nom', 'زول'),
    'quantite', 2, 'prix_achat', 1700, 'prix_vente', 2500, 'livraison', p_livraison, 'cout', p_cout, 'livraison_payee_par', p_payeur, 'frais_payes_par', coalesce(p_payeur_frais, p_payeur))));
$$;

select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
set local role authenticated;

select pg_temp.ligne('01000000-0000-0000-0000-000000000001', 'client');
select pg_temp.ligne('01000000-0000-0000-0000-000000000002', 'boutique');
select pg_temp.ligne('01000000-0000-0000-0000-000000000003', null);

select is((select frais_payes_par from public.operations_vente where id = '01000000-0000-0000-0000-000000000001'), 'client', 'payé par le client');
select is((select frais_payes_par from public.operations_vente where id = '01000000-0000-0000-0000-000000000002'), 'boutique', 'payé par la boutique');
select is((select frais_payes_par from public.operations_vente where id = '01000000-0000-0000-0000-000000000003'), 'boutique', 'sans précision (ancienne application) : à la charge de la boutique, comme avant');

select is((select count(*)::integer from jsonb_array_elements(public.liste_operations_vente(current_setting('t.a')::uuid)) o where o ->> 'frais_payes_par' = 'client'), 1, 'la liste renvoie qui paie');

-- Modifier une ligne change aussi le payeur
select pg_temp.ligne('01000000-0000-0000-0000-000000000002', 'client');
select is((select frais_payes_par from public.operations_vente where id = '01000000-0000-0000-0000-000000000002'), 'client', 'la modification change le payeur');
select is((select livraison from public.operations_vente where id = '01000000-0000-0000-0000-000000000001'), 1500::numeric, 'les montants sont conservés quel que soit le payeur');

-- Livraison et frais ont chacun leur payeur
select pg_temp.ligne('01000000-0000-0000-0000-000000000005', 'client', 'boutique');
select pg_temp.ligne('01000000-0000-0000-0000-000000000006', 'boutique', 'client');
select is((select livraison_payee_par || '/' || frais_payes_par from public.operations_vente where id = '01000000-0000-0000-0000-000000000005'), 'client/boutique', 'livraison payée par le client, frais par la boutique');
select is((select livraison_payee_par || '/' || frais_payes_par from public.operations_vente where id = '01000000-0000-0000-0000-000000000006'), 'boutique/client', 'livraison payée par la boutique, frais par le client');
select is((select count(*)::integer from jsonb_array_elements(public.liste_operations_vente(current_setting('t.a')::uuid)) o where o ->> 'livraison_payee_par' = 'client' and o ->> 'frais_payes_par' = 'boutique'), 1, 'la liste renvoie les deux payeurs');

select throws_like($$select pg_temp.ligne('01000000-0000-0000-0000-000000000004', 'voisin')$$, 'parametres_invalides%', 'payeur de la livraison inconnu refusé');
select throws_like($$select pg_temp.ligne('01000000-0000-0000-0000-000000000007', 'boutique', 'voisin')$$, 'parametres_invalides%', 'payeur des frais inconnu refusé');
reset role;

select * from finish();
rollback;
