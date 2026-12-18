# Décisions d'architecture et plan de réalisation

Source de vérité fonctionnelle : [cahier_des_charges.md](cahier_des_charges.md).
En cas de conflit entre le cahier et ce document, **ce document prime**.

## 1. Décisions imposées

| Sujet | Décision |
| --- | --- |
| Backend | Supabase uniquement (PostgreSQL, Auth, Storage, Edge Functions, Realtime). Aucun autre serveur. |
| Mobile | Flutter, **GetX** (état, navigation, injection). Pas de Riverpod. Cache hors ligne Drift/SQLite, file d'attente (outbox), UUID générés côté appareil, opérations idempotentes. |
| Web | React + Vite + TypeScript, TanStack Query, react-router, i18next, Tailwind. Pas de Next.js. Balises SEO via React Helmet (paquet maintenu `react-helmet-async`). |
| Langues | Arabe par défaut (RTL) dans les 3 apps, bascule en français. Fichiers de traduction `ar` et `fr`. |
| Base de données | Noms de tables, colonnes, statuts et fonctions SQL en français (snake_case sans accents). Chaque nom a `nom_ar` / `nom_fr` (idem `description_ar` / `description_fr`). Multi-tenant par `boutique_id` + RLS sur toutes les tables, aucune table sans politique. |
| Authentification mobile + boutique en ligne | Identifiant = numéro de téléphone, mot de passe = code à 4 chiffres. Edge Function `connexion_telephone_pin` : le code est converti côté serveur en secret d'authentification (HMAC-SHA256 avec un poivre serveur), 5 tentatives puis verrouillage temporaire. |
| Authentification admin | Numéro de téléphone (nom d'utilisateur) + mot de passe, sans 2FA (décision de l'utilisateur, remplace « email + mot de passe + 2FA TOTP » du cahier des charges). Identifiant Auth technique `<chiffres>@admin.invalid`. |
| PDF | **Aucun PDF enregistré.** Documents (devis, BL, facture, avoir, ticket) stockés en base : en-tête figé (`jsonb`) + lignes + paiements. PDF généré à la demande côté appareil (`pdf` + `printing`) ou côté web (`@react-pdf/renderer`). Pas de bucket `documents`, pas de colonne `pdf_url`. |
| Fiscalité | **Aucune taxe, TVA ni fiscalité** : ni table, ni colonne, ni champ, ni écran. |
| Sous-domaine | Attribué à la création, non modifiable par la commerçante (lecture seule dans le mobile) ; modifiable uniquement depuis `app_admin` (garanti par trigger). Domaine personnalisé configurable. |
| Catalogue | Catégories ordonnables (colonne `ordre`), produits épinglables en tête (`epingle`, `ordre_epinglage`) et appliqué sur la boutique en ligne. |
| Stock | Jamais modifié directement : mouvements (`mouvements_stock`, append-only) et lots (`lots_stock`). Consommation FIFO (FEFO si date d'expiration), coût figé sur les lignes de vente. Stock négatif interdit par défaut. |
| Transferts | A envoie (vente chez A, sortie FIFO), B reçoit (achat chez B, lots au prix de cession). États : `brouillon`, `envoye`, `accepte`, `refuse`, `annule`. Refus/annulation = remise en stock + avoir. Uniquement via `envoyer_transfert` / `repondre_transfert` (SECURITY DEFINER). |
| Opérations sensibles | Fonctions SQL transactionnelles et idempotentes ; numéros sans trou, plages réservées par appareil pour le hors ligne. |
| Secrets | `service_role` jamais côté client ; secrets uniquement dans les variables des Edge Functions ; `.env.example` fournis. |
| Devise | MRU par défaut. FCM : table `appareils` + Edge Function `send-notification` (stub) ; Firebase configuré plus tard. |

## 2. Décisions d'implémentation (précisions et écarts assumés)

- **RLS par appartenance, pas par claims JWT.** Le cahier évoque des claims `boutique_id`/`role` dans le JWT. Une commerçante peut posséder plusieurs boutiques et une révocation doit être immédiate : les politiques s'appuient donc sur `prive.mes_boutiques()` et `prive.a_permission()` (lecture de `membres_boutique`), évalués une fois par requête.
- **Helpers dans le schéma `prive`** (non exposé par PostgREST). Seules les fonctions métier voulues par le cahier (`boutique_est_active`, RPC) vivent dans `public`.
- **Écritures sensibles uniquement par RPC.** `lots_stock`, `mouvements_stock`, `documents_vente`, `lignes_document_vente`, `paiements`, `commandes`… n'ont aucune politique d'écriture pour les clients : seules les fonctions `SECURITY DEFINER` écrivent. L'immuabilité d'une facture émise en découle.
- **Clés étrangères composites `(boutique_id, id)`** entre tables métier : impossible de référencer la donnée d'une autre boutique, même avec un `boutique_id` forgé.
- **Authentification : identité Auth synthétique.** Le numéro de téléphone normalisé est converti en email technique `<chiffres>@tel.invalid` (pas de dépendance à un fournisseur SMS). Les clientes de la boutique en ligne ont une identité Auth **distincte par boutique** (`c.<boutique>.<chiffres>@tel.invalid`) : un code à 4 chiffres ne peut donc pas être partagé ni verrouillé entre rôles.
- **Période de grâce = écriture autorisée** (bandeau d'alerte, §10.2). Seul `suspendu`/`ferme` bloque l'écriture (lecture seule conservée). `boutique_est_active()` renvoie vrai pour `essai`, `actif`, `grace`.
- **Réservation de stock à la création de la commande en ligne** (critère d'acceptation du §11.4) ; libérée à l'annulation, consommée à la livraison / génération du document.
- **Stock négatif optionnel** (`boutiques.parametres.stock_negatif_autorise`) : le manque est porté par un lot « découvert » (quantité négative) absorbé par les réceptions suivantes ; l'invariant « stock = somme des lots » est conservé.
- **Types générés sans Docker** : `scripts/gen_types.mjs` applique les migrations dans PGlite puis introspecte le catalogue pour produire `database.ts` (web) et `database_types.dart` (mobile).
- **Tests SQL** : fichiers pgTAP dans `supabase/tests/` (`supabase test db`). Sans Docker, `npm run test:db` rejoue les mêmes fichiers dans PGlite avec un shim pgTAP (`scripts/pglite/`).
- **Coûts masqués par vues.** `lots_stock`, `mouvements_stock`, `receptions_stock`, `lignes_*` portant un coût ne sont lisibles qu'avec « couts.voir » ; les autres rôles lisent les vues `*_vue` (coût nul) et `stock_variante`. Les vues sont `security_barrier`, en lecture seule, filtrées par permission. Le prix de vente n'est pas masqué à la magasinière (donnée publique) : seul l'écran le cache.
- **Hors ligne = outbox idempotente.** Ventes, entrées/sorties/inventaires, paiements et sessions de caisse sont écrits dans une file SQLite (Drift) avec des UUID d'appareil, puis rejoués vers les RPC. Erreur réseau : reprise automatique ; erreur métier (stock insuffisant…) : l'opération passe « en échec » et la commerçante décide (relancer / abandonner). Création de produits, référentiels et paramètres : connexion requise (cahier §5.13).
- **Numéros hors ligne.** `reserver_plage_numeros` accorde 20 numéros par appareil ; une vente hors ligne consomme la plage locale. Sans plage, le serveur attribue le numéro à la synchronisation (l'écran affiche « numéro en attente »). Réserve plafonnée à 25 numéros non utilisés par appareil.
- **Montants.** Chiffres occidentaux (lecture sûre en caisse), MRU sans décimales ; dates localisées (`intl`).
- **Polices PDF.** Amiri (SIL OFL 1.1) embarquée dans l'app mobile et les deux apps web pour rendre l'arabe dans les PDF générés à la demande.
- **Documents Phase 1.** La caisse émet des factures et tickets ; la facture d'une commande en ligne est générée par `generer_document_commande` (la BL et les devis arrivent en phase 2).
- **Nom du paquet SEO** : `react-helmet-async` (fork maintenu de React Helmet, compatible React 18/19).

## 3. Plan par phase

### Phase 0 — Socle
1. Monorepo, scripts npm, README, `.gitignore`, `.gitattributes`, scripts.
2. `supabase/config.toml`, migrations de base (profils, commercantes, boutiques, membres_boutique, roles, permissions_role, plans, abonnements, paiements_abonnement, journal_audit, appareils, notifications), RLS, `boutique_est_active`.
3. Edge Functions `connexion_telephone_pin`, `admin-create-merchant`, `invite-member` + `_shared`.
4. Génération des types (TS + Dart).
5. Squelettes des 3 apps : i18n ar/fr + RTL, thème, routing, authentification.
6. Tests pgTAP (isolement RLS de base), tests Vitest / Flutter de l'authentification.

### Phase 1 — MVP
1. Migrations : référentiels, produits, stock, ventes/documents, commandes, site, fonctions métier, Storage.
2. `app_admin` : tableau de bord, commerçantes, boutiques, plans, abonnements, paiements, sites/sous-domaines, utilisateurs internes, audit, notifications.
3. `app_commercante` : onboarding, référentiels, produits/variantes, stock, POS (scan, paiements multiples, ventes suspendues, session de caisse), facture PDF à la demande + WhatsApp, clients, commandes temps réel.
4. `app_boutique` : résolution par domaine, accueil, catalogue, fiche produit, panier, checkout, suivi, compte cliente, thèmes (variables CSS), SEO, PWA.
5. Tests : pgTAP (RLS toutes tables, FIFO, stock ≥ 0, numérotation), Flutter, Vitest.

### Phase 2 — V1 (hors périmètre de cette livraison)
Devis, BL, avoirs, conversion, transferts, gestion du site depuis le mobile, rapports, hors ligne complet, impression Bluetooth, domaines personnalisés (`domain-verify`), FCM, crons, export.

## 4. Journal des phases

### Phase 0 — Socle (terminée)

**Fait**
- Monorepo, scripts npm, README, guide de déploiement, `.gitignore` / `.gitattributes`.
- Migrations : `profils`, `commercantes`, `boutiques`, `permissions`, `roles`, `permissions_role`, `membres_boutique`, `plans`, `abonnements`, `paiements_abonnement`, `journal_audit` (immuable), `appareils`, `notifications`, `tentatives_connexion` ; helpers RLS (`prive.*`), `boutique_est_active`, quotas de plan, triggers de protection de colonnes (slug, statut, rôles), audit.
- Edge Functions : `connexion_telephone_pin`, `admin-create-merchant`, `invite-member`, `reset-pin`, `changer-code` + modules partagés testés (Deno).
- Génération des types TypeScript et Dart (`scripts/gen_types.mjs`, sans Docker).
- Squelettes : `app_admin` (login téléphone + mot de passe, i18n ar/fr + RTL, thème clair/sombre), `app_boutique` (i18n, RTL, thème par variables CSS, connexion cliente, Helmet), `app_commercante` (GetX, ARB ar/fr, RTL, thème, routage + garde, connexion téléphone + code).
- Tests : 47 tests SQL (RLS, quotas, audit, verrouillage), 8 Deno, 9 + 11 Vitest, 15 Flutter.

**Reste** : voir la phase 1.

### Phase 1 — MVP (terminée)

**Fait**
- **Base de données** : référentiels (catégories ordonnables, modèles, couleurs `#hex`, tailles, marques, unités, modes de paiement, clientes, fournisseurs, zones, motifs), produits / variantes / images (EAN-13 interne, slug SEO, épinglage), stock (réceptions, lots FIFO/FEFO, mouvements en ajout seul, ajustements, `stock_variante`), documents de vente (en-tête figé `jsonb`, lignes, paiements, sessions de caisse, dépenses), numérotation sans trou + plages par appareil, commandes en ligne (réservation de stock, historique, RPC publique anti-spam), site (domaines, thèmes, paramètres, sections, pages, bannières), comptes clientes, vues publiques, Storage (`product-images`, `shop-assets`, `payment-proofs`).
- **Fonctions SQL** : `creer_boutique_avec_defauts`, `attribuer_numero_document`, `reserver_plage_numeros`, `enregistrer_vente`, `enregistrer_paiement`, `recevoir_stock`, `ajuster_stock`, `ouvrir/fermer_session_caisse`, `passer_commande_en_ligne`, `suivre_commande`, `joindre_justificatif_commande`, `changer_statut_commande`, `generer_document_commande`, `resoudre_boutique`, `tableau_de_bord`, `admin_statistiques`, `admin_quotas_boutique`.
- **Edge Functions** : + `inscription-cliente`, `send-notification` (stub FCM), `admin-create-staff`.
- **app_admin** : tableau de bord (MRR, expirations, évolution), commerçantes (création + code initial WhatsApp, réinitialisation), boutiques (suspension, quotas), plans, abonnements, paiements (justificatif, reçu PDF), sites / sous-domaines, équipe interne, journal d'audit (CSV), notifications.
- **app_commercante** : onboarding, référentiels (couleurs avec sélecteur hex, glisser-déposer des catégories, création à la volée), produits + génération de variantes, stock (entrées, sorties, inventaire, lots, historique), POS (scan, grille, variantes, paiements multiples, rendu de monnaie, ventes suspendues, session de caisse + rapport Z), facture PDF à la demande + partage WhatsApp, clientes (dettes, règlement réparti, relance), commandes temps réel, paramètres (profil, employées, abonnement, site en lecture seule), notifications, synchronisation.
- **app_boutique** : résolution par domaine, accueil par sections, catalogue (filtres, épinglés en tête, ordre des catégories), fiche produit (variantes, WhatsApp), panier persistant, checkout sans compte, preuve de paiement, suivi, compte cliente, thèmes par variables CSS, SEO (Helmet + JSON-LD), PWA.
- **Suivi de commande** : le téléphone seul suffit (`suivre_commandes_par_telephone`, 10 dernières commandes, sans adresse ni nom) ; le numéro de commande reste possible. Compromis assumé (demande du produit) : qui connaît un numéro peut voir les articles et montants de ses commandes ; atténué par la limitation de débit (20/h par numéro, 60/h par IP).
- **Tests** : 211 tests SQL (isolement RLS sur toutes les tables et vues, FIFO/FEFO, stock jamais négatif, numérotation sans doublon, idempotence, commandes, Storage, quotas) ; 8 Deno ; Vitest (admin 12, boutique 36) ; Flutter 75 (cart, outbox, plages, PDF arabe/français, charge utile des ventes, contrôleurs GetX).

## Phase 2 — V1 (livrée)

- **Documents** : devis (brouillon → envoyé → accepté/refusé, expiration quotidienne, aucun impact stock), bons de livraison (sortie de stock FIFO/FEFO à la validation, coût figé), facture issue d'un devis ou de BL regroupés (`convertir_document`, sans seconde sortie de stock pour les BL, liens `documents_liens`), avoirs (retour en stock optionnel ; règlement imputé d'abord sur le reste dû, puis remboursé, puis crédité à la cliente), annulation motivée (refusée si la facture est encaissée : avoir). `emettre_document` accepte désormais la facturation sans stock, l'échéance et le document source.
- **Transferts** : `envoyer_transfert` (sortie immédiate), `repondre_transfert` (acceptation avec correspondance ou création des produits et prix de vente propres, lots au prix de transfert ; refus : le stock revient au coût d'origine), `annuler_transfert`. Suivi financier : à l'acceptation, la destinataire devient cliente de l'émettrice et l'émettrice fournisseur de la destinataire (solde dû). Pas de facture générée entre les deux boutiques (simplification V1). Le coût d'achat de l'émettrice n'est jamais exposé (RPC `liste_transferts` / `detail_transfert`).
- **Rapports** (`rapport_*`, permission `rapports.financiers`, marges avec `couts.voir`) : nets d'avoirs, périodes en dates locales de la boutique ; export CSV (Excel) et PDF côté mobile.
- **Hors ligne** : l'outbox couvre aussi dépenses et clientes (`enregistrer_depense`, `enregistrer_client`, idempotentes) ; les 30 derniers documents sont consultables sans réseau ; une vente synchronisée qui rend le stock négatif crée une alerte (`ecart_stock`) à valider (mouvement d'ajustement tracé). Création de produits, import et paramètres du site restent en ligne.
- **Impression Bluetooth** : reçu dessiné en bitmap (Amiri) puis envoyé en ESC/POS raster (58/80 mm) : l'arabe fonctionne sur tout modèle sans page de codes. Android uniquement ; non validée sur imprimante physique dans cet environnement.
- **Gestion du site depuis le mobile** : domaine personnalisé (instructions DNS, `domain-verify`), identité visuelle avec aperçu en direct, brouillon (`config_brouillon`) puis publication, bannières, sections et pages, paramètres de vente, zones de livraison, catalogue en ligne (visibilité, épinglage et ordre).
- **Edge Functions** : `domain-verify` (DNS-over-HTTPS + rattachement Vercel), `subscription-cron` (rappels J-7/J-3/J-1, grâce 7 jours, suspension, expiration des devis), `stock-alerts-cron` (stock, lots, impayés échus), `on-order-created` (push), `export-data` (CSV par table), `send-notification` avec FCM HTTP v1 réel. Les crons sont protégés par un secret partagé (`x-cron-secret`), pas par un JWT.
- **FCM** : jeton enregistré par `enregistrer_jeton_fcm` (unique, réattribué si l'appareil change de compte) ; configuration Firebase mobile par `--dart-define` (aucun fichier `google-services.json`).
- **Tests** : pgTAP 329 ; Deno 16 ; Vitest inchangé ; Flutter 148.

**Reste / limites connues**
- Hors Phase 2 V1 : `admin-impersonate` ; `storefront-sitemap` ; paiements fournisseurs ; favoris / coupons ; modules éditeur Support, base d'aide, paramètres globaux ; facture entre boutiques lors d'un transfert ; export Excel natif (le CSV s'ouvre dans Excel) ; aperçu du site dans un vrai navigateur embarqué (l'aperçu est une maquette qui reprend couleurs, forme, police, grille et style) ; impression Bluetooth sur iOS.
- Vérification : les tests SQL tournent dans PGlite (Postgres WASM) avec un shim pgTAP ; la CLI Supabase/Docker n'était pas disponible ici (à relancer avec `npx supabase test db`). Les Edge Functions sont typées et leurs modules partagés testés, mais non exécutées face à un projet Supabase réel. L'app Flutter est validée par analyse statique et tests, non exécutée sur un appareil dans cet environnement.

## Boutiques « vente sur commande »

- **Type de boutique** (`boutiques.mode_gestion` : `pos` par défaut, ou `commande`), choisi par l'éditeur à la création dans `app_admin` ; non modifiable par la commerçante. Spécification fonctionnelle : la feuille [مبيعات السمك.xlsx](مبيعات%20السمك.xlsx).
- **Une opération = une ligne de la feuille** (`operations_vente`). Bénéfice d'une ligne = quantité × (prix de vente − prix d'achat) − livraison − frais ; bénéfice net = somme − dépenses de la période. Les totaux ne sont pas stockés.
- **Référentiels** : `articles_vente` (créés à la volée, derniers prix reproposés), `types_couts` (frais directs), et `categories_depenses` / `depenses` existantes pour les frais indirects.
- **Clientes automatiques** : `enregistrer_operation_vente` retrouve la cliente par téléphone (sinon par nom) ou la crée dans `clients`.
- **Droits** : saisie avec `pos.vendre` ; une vendeuse ne voit que ses propres lignes ; le bilan demande `couts.voir` et `depenses.gerer`.
- **Hors ligne** : saisies, modifications et suppressions passent par l'outbox existante.

## Modification d'une commerçante par l'éditeur

- Une seule porte d'entrée : l'Edge Function `admin-update-merchant` (noms, contacts, code, numéro de connexion, fiche boutique, sous-domaine, domaine personnalisé). Seuls les champs modifiés sont envoyés.
- Le secret Auth étant calculé à partir du numéro, un changement de numéro pose toujours un code en même temps (saisi, sinon généré). Il est réservé au super admin.
- Le sous-domaine est écrit à la fois dans `boutiques.slug` et `domaines_boutique.sous_domaine`.
- Le changement Auth est la dernière étape (l'ancien mot de passe ne peut pas être restauré) ; en cas d'échec, les écritures en base déjà faites sont annulées.

## Commandes à plusieurs lignes et reçu (boutiques « vente sur commande »)

- Une commande = plusieurs `operations_vente` qui partagent `commande_id` (choisi par l'appareil). Chaque ligne reste une opération : bilan, synchronisation hors ligne et droits ne changent pas. Une vente sans `commande_id` est sa propre commande.
- La livraison et les frais de la commande sont portés par sa première ligne (comptés une seule fois).
- Le reçu (type `recu`) est facultatif : imprimer (A4 ou Bluetooth), partager en PDF ou envoyer par WhatsApp. Il montre produits, quantités et prix de vente ; jamais prix d'achat, livraison, frais ni bénéfice.
- Le lien WhatsApp ajoute l'indicatif 222 à un numéro local de 8 chiffres.

## Qui paie la livraison et les frais (boutiques « vente sur commande »)

- Deux choix indépendants par commande : `livraison_payee_par` et `frais_payes_par` (`client` par défaut dans l'application, `boutique` pour une ancienne donnée ou une ancienne version de l'application, ce qui conserve les bénéfices passés).
- Payé par le client : le montant figure sur le reçu et s'ajoute à son total, mais ne compte pas dans le résultat. Payé par la boutique : il figure sur le reçu comme offert et se déduit du bénéfice.
- Le bilan sépare « à notre charge » (livraison, frais) de « payés par les clients » (hors résultat).

## Vocabulaire neutre pour les clients

- Les textes destinés aux clients ou parlant d'eux ne supposent pas leur genre : « الزبون » en arabe, « client(e) » ou un nom neutre (« clientèle », « fiche client ») en français. La commerçante reste au féminin.
