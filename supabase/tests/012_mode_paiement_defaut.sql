-- Mode de paiement par défaut : en choisir un autre retire l'ancien, sans toucher aux autres boutiques.
begin;
create extension if not exists pgtap with schema extensions;
select plan(5);

insert into auth.users (id, email) values ('a0000000-0000-0000-0000-00000000000a', 'owner@test.local');
insert into public.profils (id, nom_fr, telephone) values ('a0000000-0000-0000-0000-00000000000a', 'Owner', '22236000001');
insert into public.commercantes (id, utilisateur_id, nom_fr, telephone)
values ('a1000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-00000000000a', 'Commerçante', '22236000001');
insert into public.plans (id, code, nom_ar, nom_fr, limites) values ('f0000000-0000-0000-0000-000000000001', 'test_illimite', 'اختبار', 'Test', '{}'::jsonb);
select public.creer_boutique_avec_defauts('a1000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-000000000001', 'Boutique A', 'boutique-a',
                                          p_id => 'a2000000-0000-0000-0000-000000000001');
select public.creer_boutique_avec_defauts('a1000000-0000-0000-0000-000000000001', 'f0000000-0000-0000-0000-000000000001', 'Boutique B', 'boutique-b',
                                          p_id => 'b2000000-0000-0000-0000-000000000001');

select set_config('request.jwt.claims', '{"sub":"a0000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);
set local role authenticated;

select lives_ok($$update public.modes_paiement set par_defaut = true where boutique_id = 'a2000000-0000-0000-0000-000000000001' and nom_fr = 'Bankily'$$,
  'un autre mode peut devenir le mode par défaut');
select is((select string_agg(nom_fr, ',') from public.modes_paiement where boutique_id = 'a2000000-0000-0000-0000-000000000001' and par_defaut),
  'Bankily', 'un seul mode par défaut : le dernier choisi');
select lives_ok($$insert into public.modes_paiement (boutique_id, nom_fr, type, par_defaut) values ('a2000000-0000-0000-0000-000000000001', 'Nouveau', 'mobile_money', true)$$,
  'un nouveau mode peut être créé comme mode par défaut');
select is((select string_agg(nom_fr, ',') from public.modes_paiement where boutique_id = 'a2000000-0000-0000-0000-000000000001' and par_defaut),
  'Nouveau', 'le nouveau mode remplace l''ancien');
reset role;

select is((select count(*)::int from public.modes_paiement where boutique_id = 'b2000000-0000-0000-0000-000000000001' and par_defaut),
  1, 'l''autre boutique garde son mode par défaut');

select * from finish();
rollback;
