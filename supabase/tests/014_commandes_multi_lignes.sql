-- Commande « sur commande » à plusieurs lignes (plusieurs types de produit) : regroupement, totaux, modification.
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'owner@test.local');
select set_config('t.a', public.creer_commercante_avec_boutique(jsonb_build_object(
  'utilisateur_id', 'a0000000-0000-0000-0000-00000000000a', 'nom_fr', 'Poissons', 'telephone', '22236000001',
  'boutique', jsonb_build_object('nom_fr', 'Poissons', 'mode_gestion', 'commande'))) ->> 'boutique_id', true);
insert into public.plans (id, code, nom_ar, nom_fr, limites) values ('f0000000-0000-0000-0000-000000000001', 'test_illimite', 'اختبار', 'Test', '{}'::jsonb);
update public.abonnements set plan_id = 'f0000000-0000-0000-0000-000000000001';

create function pg_temp.ligne(p_id text, p_commande text, p_article text, p_qte numeric, p_achat numeric, p_vente numeric, p_livraison numeric default 0, p_cout numeric default 0)
returns jsonb language sql as $$
  select public.enregistrer_operation_vente(jsonb_build_object(
    'id', p_id, 'commande_id', p_commande, 'boutique_id', current_setting('t.a'),
    'client', '{"nom":"أم خالد","telephone":"22 45 10 03"}'::jsonb, 'article', jsonb_build_object('nom', p_article),
    'quantite', p_qte, 'prix_achat', p_achat, 'prix_vente', p_vente, 'livraison', p_livraison, 'cout', p_cout));
$$;

select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
set local role authenticated;

-- Une commande de trois types de poisson ; la livraison est portée par la première ligne.
select pg_temp.ligne('01000000-0000-0000-0000-000000000001', '0c000000-0000-0000-0000-000000000001', 'سق صغير', 5, 2000, 3000, 1500);
select pg_temp.ligne('01000000-0000-0000-0000-000000000002', '0c000000-0000-0000-0000-000000000001', 'كبارو', 4, 2000, 2500);
select pg_temp.ligne('01000000-0000-0000-0000-000000000003', '0c000000-0000-0000-0000-000000000001', 'زول', 2, 1700, 2500);
-- Une ancienne vente, sans commande
select pg_temp.ligne('01000000-0000-0000-0000-000000000004', null, 'فيلة', 1, 2000, 4000);

select is((select count(*)::integer from public.operations_vente where commande_id = '0c000000-0000-0000-0000-000000000001'), 3, 'trois lignes dans la même commande');
select is((select count(distinct client_id)::integer from public.operations_vente), 1, 'la cliente est enregistrée une seule fois pour toute la commande');
select is((select count(*)::integer from public.clients), 1, 'une seule fiche cliente');
select is((select sum(quantite * prix_vente) from public.operations_vente where commande_id = '0c000000-0000-0000-0000-000000000001'), 30000::numeric, 'total de vente de la commande');
select is((select sum(quantite * (prix_vente - prix_achat) - livraison - cout) from public.operations_vente where commande_id = '0c000000-0000-0000-0000-000000000001'), 7100::numeric, 'bénéfice de la commande, livraison comprise');
select is((select commande_id from public.operations_vente where id = '01000000-0000-0000-0000-000000000004'), null, 'une vente sans commande reste valide');

-- La liste expose la commande
select is((select count(*)::integer from jsonb_array_elements(public.liste_operations_vente(current_setting('t.a')::uuid)) o where o ->> 'commande_id' = '0c000000-0000-0000-0000-000000000001'), 3, 'la liste renvoie le regroupement');

-- Modification d'une ligne : la commande est conservée si l'appareil ne la renvoie pas
select pg_temp.ligne('01000000-0000-0000-0000-000000000002', null, 'كبارو', 6, 2000, 2500);
select is((select commande_id from public.operations_vente where id = '01000000-0000-0000-0000-000000000002'), '0c000000-0000-0000-0000-000000000001'::uuid, 'modifier sans renvoyer la commande ne la détache pas');
select is((select quantite::integer from public.operations_vente where id = '01000000-0000-0000-0000-000000000002'), 6, 'la quantité est modifiée');

-- Une ancienne vente rejoint une commande en étant modifiée
select pg_temp.ligne('01000000-0000-0000-0000-000000000004', '01000000-0000-0000-0000-000000000004', 'فيلة', 1, 2000, 4000);
select is((select commande_id from public.operations_vente where id = '01000000-0000-0000-0000-000000000004'), '01000000-0000-0000-0000-000000000004'::uuid, 'une ancienne vente reçoit sa commande');

-- Retirer une ligne de la commande
select public.supprimer_operation_vente(jsonb_build_object('id', '01000000-0000-0000-0000-000000000003', 'boutique_id', current_setting('t.a')));
select is((select count(*)::integer from jsonb_array_elements(public.liste_operations_vente(current_setting('t.a')::uuid)) o where o ->> 'commande_id' = '0c000000-0000-0000-0000-000000000001'), 2, 'la ligne retirée disparaît de la commande');
reset role;
select is((select count(*)::integer from public.operations_vente where commande_id = '0c000000-0000-0000-0000-000000000001'), 3, 'suppression logique : la ligne est conservée côté base');

select * from finish();
rollback;
