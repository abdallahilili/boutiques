-- Boutiques « vente sur commande » : type à la création, calculs de la feuille Excel, clientes automatiques,
-- idempotence hors ligne, droits.
begin;
create extension if not exists pgtap with schema extensions;
select plan(35);

insert into auth.users (id, email) values
  ('a0000000-0000-0000-0000-00000000000a', 'owner@test.local'),
  ('c0000000-0000-0000-0000-00000000000c', 'vendeuse@test.local'),
  ('e0000000-0000-0000-0000-00000000000e', 'autre@test.local');
insert into public.profils (id, nom_fr, telephone) values
  ('c0000000-0000-0000-0000-00000000000c', 'Vendeuse', '22236000003');

-- Création par l'éditeur : une boutique de chaque type
select set_config('t.a', public.creer_commercante_avec_boutique(jsonb_build_object(
  'utilisateur_id', 'a0000000-0000-0000-0000-00000000000a', 'nom_fr', 'Poissons', 'telephone', '22236000001',
  'boutique', jsonb_build_object('nom_fr', 'Poissons', 'mode_gestion', 'commande'))) ->> 'boutique_id', true);
select set_config('t.e', public.creer_commercante_avec_boutique(jsonb_build_object(
  'utilisateur_id', 'e0000000-0000-0000-0000-00000000000e', 'nom_fr', 'Sacs', 'telephone', '22236000009',
  'boutique', jsonb_build_object('nom_fr', 'Sacs'))) ->> 'boutique_id', true);

select is((select mode_gestion::text from public.boutiques where id = current_setting('t.a')::uuid), 'commande', 'type « commande » choisi à la création');
select is((select mode_gestion::text from public.boutiques where id = current_setting('t.e')::uuid), 'pos', 'sans type précisé : caisse et stock');
select is((select string_agg(nom_ar, '،' order by ordre) from public.types_couts where boutique_id = current_setting('t.a')::uuid),
  'توصيل،ثلج،أكياس،تنظيف السمك،أخرى', 'types de frais de la feuille Excel');
select is((select count(*)::integer from public.categories_depenses where boutique_id = current_setting('t.a')::uuid), 7, 'dépenses types de la feuille Excel');
select is((select count(*)::integer from public.categories_depenses where boutique_id = current_setting('t.a')::uuid and nom_fr = 'Loyer'), 0, 'pas les dépenses types d''une boutique à caisse');
select is((select count(*)::integer from public.types_couts where boutique_id = current_setting('t.e')::uuid), 0, 'une boutique à caisse ne reçoit pas de types de frais');
select is((select count(*)::integer from public.categories_depenses where boutique_id = current_setting('t.e')::uuid), 5, 'une boutique à caisse garde ses dépenses types');

insert into public.plans (id, code, nom_ar, nom_fr, limites) values ('f0000000-0000-0000-0000-000000000001', 'test_illimite', 'اختبار', 'Test', '{}'::jsonb);
update public.abonnements set plan_id = 'f0000000-0000-0000-0000-000000000001';
insert into public.membres_boutique (boutique_id, utilisateur_id, role_id)
values (current_setting('t.a')::uuid, 'c0000000-0000-0000-0000-00000000000c', (select id from public.roles where boutique_id is null and cle = 'vendeuse'));

create function pg_temp.saisir(p_id text, p_client jsonb, p_article text, p_qte numeric, p_achat numeric, p_vente numeric, p_livraison numeric default 0, p_cout numeric default 0)
returns jsonb language sql as $$
  select public.enregistrer_operation_vente(jsonb_build_object(
    'id', p_id, 'boutique_id', current_setting('t.a'), 'client', p_client, 'article', jsonb_build_object('nom', p_article),
    'quantite', p_qte, 'prix_achat', p_achat, 'prix_vente', p_vente, 'livraison', p_livraison, 'cout', p_cout));
$$;

select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
set local role authenticated;

-- Les quatre lignes de la feuille « المبيعات »
select pg_temp.saisir('01000000-0000-0000-0000-000000000001', '{"nom":"أم خالد","telephone":"22 45 10 03"}', 'سق صغير', 5, 2000, 3000);
select pg_temp.saisir('01000000-0000-0000-0000-000000000002', '{"nom":"أم خالد","telephone":"+222 22451003"}', 'كبارو', 4, 2000, 2500);
select pg_temp.saisir('01000000-0000-0000-0000-000000000003', '{"nom":"أم خالد","telephone":"22451003"}', 'زول', 2, 1700, 2500);
select pg_temp.saisir('01000000-0000-0000-0000-000000000004', '{"nom":"يعلي","telephone":"36 30 52 89"}', 'فيلة', 1, 2000, 4000, 1500);

-- La feuille « الملخص »
select is((select sum(quantite) from public.operations_vente), 12::numeric, 'quantité totale : 12');
select is((select sum(quantite * prix_achat) from public.operations_vente), 23400::numeric, 'total des achats : 23 400');
select is((select sum(quantite * prix_vente) from public.operations_vente), 34000::numeric, 'total des ventes : 34 000');
select is((select sum(livraison) from public.operations_vente), 1500::numeric, 'total livraison : 1 500');
select is((select sum(quantite * (prix_vente - prix_achat) - livraison - cout) from public.operations_vente), 9100::numeric, 'bénéfice des ventes : 9 100');

-- Clientes et articles créés tout seuls, sans doublon
select is((select count(*)::integer from public.clients), 2, 'deux clientes enregistrées automatiquement');
select is((select count(distinct client_id)::integer from public.operations_vente), 2, 'le même numéro, écrit de trois façons, donne une seule cliente');
select is((select count(*)::integer from public.articles_vente), 4, 'les quatre produits sont entrés au référentiel');
select pg_temp.saisir('01000000-0000-0000-0000-000000000005', '{"nom":"يعلي"}', ' فيلة ', 1, 2100, 4100);
select is((select count(*)::integer from public.clients), 2, 'sans téléphone : la cliente est retrouvée par son nom');
select is((select count(*)::integer from public.articles_vente), 4, 'un produit déjà connu n''est pas dupliqué');
select is((select prix_vente from public.articles_vente where nom_ar = 'فيلة'), 4100::numeric, 'le dernier prix de vente est proposé la fois suivante');

-- Rejeu, modification, suppression
select pg_temp.saisir('01000000-0000-0000-0000-000000000005', '{"nom":"يعلي"}', 'فيلة', 3, 2100, 4100, 0, 200);
select is((select count(*)::integer from public.operations_vente), 5, 'même identifiant : pas de seconde ligne');
select is((select quantite::integer from public.operations_vente where id = '01000000-0000-0000-0000-000000000005'), 3, 'même identifiant : la ligne est modifiée');
select is((public.supprimer_operation_vente(jsonb_build_object('id', '01000000-0000-0000-0000-000000000005', 'boutique_id', current_setting('t.a')))) ->> 'supprimee', 'true', 'suppression');
select is(jsonb_array_length(public.liste_operations_vente(current_setting('t.a')::uuid)), 4, 'la liste exclut les lignes supprimées');
select is((pg_temp.saisir('01000000-0000-0000-0000-000000000005', '{"nom":"يعلي"}', 'فيلة', 1, 2100, 4100)) ->> 'supprimee', 'true', 'le rejeu d''une création ne ressuscite pas une ligne supprimée');

select throws_like($$select pg_temp.saisir('01000000-0000-0000-0000-000000000006', null, 'فيلة', 0, 2000, 3000)$$, 'parametres_invalides%', 'quantité nulle refusée');
select throws_ok($$insert into public.operations_vente (boutique_id, article_id, quantite, prix_achat, prix_vente) select boutique_id, id, 1, 1, 1 from public.articles_vente limit 1$$, '42501', null, 'aucune écriture directe dans la table');
select throws_ok($$update public.boutiques set mode_gestion = 'pos' where id = current_setting('t.a')::uuid$$, '42501', null, 'la commerçante ne change pas le type de sa boutique');
reset role;

-- La vendeuse saisit, mais ne voit que ses propres lignes
select set_config('request.jwt.claims', '{"sub":"c0000000-0000-0000-0000-00000000000c","role":"authenticated"}', true);
set local role authenticated;
select pg_temp.saisir('01000000-0000-0000-0000-000000000007', '{"nom":"Aicha","telephone":"36000055"}', 'كبارو', 1, 2000, 2500);
select is(jsonb_array_length(public.liste_operations_vente(current_setting('t.a')::uuid)), 1, 'la vendeuse ne voit que ses propres saisies');
select throws_ok($$select public.supprimer_operation_vente(jsonb_build_object('id', '01000000-0000-0000-0000-000000000001', 'boutique_id', current_setting('t.a')))$$, '42501', null, 'la vendeuse ne supprime pas la saisie d''une autre');
reset role;

-- Une autre commerçante ne voit rien et ne peut rien saisir
select set_config('request.jwt.claims', '{"sub":"e0000000-0000-0000-0000-00000000000e","role":"authenticated"}', true);
set local role authenticated;
select is(jsonb_array_length(public.liste_operations_vente(current_setting('t.a')::uuid)), 0, 'isolation entre boutiques');
select throws_ok($$select pg_temp.saisir('01000000-0000-0000-0000-000000000008', null, 'x', 1, 1, 2)$$, '42501', null, 'saisie dans la boutique d''une autre refusée');
select throws_like($$select public.enregistrer_operation_vente(jsonb_build_object('id', '01000000-0000-0000-0000-000000000009', 'boutique_id', current_setting('t.e'), 'article', jsonb_build_object('nom', 'x'), 'quantite', 1, 'prix_achat', 1, 'prix_vente', 2))$$, 'mode_gestion_invalide%', 'pas de saisie « sur commande » dans une boutique à caisse');
reset role;

-- L'éditeur change le type d'une boutique existante, dans les deux sens
insert into auth.users (id, email) values ('d0000000-0000-0000-0000-00000000000d', 'admin@test.local');
insert into public.profils (id, nom_fr, email, role_plateforme) values ('d0000000-0000-0000-0000-00000000000d', 'Admin', 'admin@test.local', 'super_admin');
select set_config('request.jwt.claims', '{"sub":"d0000000-0000-0000-0000-00000000000d","role":"authenticated"}', true);
set local role authenticated;
select lives_ok($$update public.boutiques set mode_gestion = 'commande' where id = current_setting('t.e')::uuid$$, 'l''éditeur passe une boutique à caisse en vente sur commande');
reset role;
select is((select count(*)::integer from public.types_couts where boutique_id = current_setting('t.e')::uuid), 5, 'la boutique convertie reçoit les types de frais');
set local role authenticated;
select lives_ok($$update public.boutiques set mode_gestion = 'pos' where id = current_setting('t.a')::uuid$$, 'l''éditeur repasse une boutique en caisse avec stock');
reset role;
select is((select count(*)::integer from public.operations_vente where boutique_id = current_setting('t.a')::uuid), 6, 'changer de type ne supprime aucune vente');

select * from finish();
rollback;
