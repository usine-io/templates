# CLAUDE.md — harnais d'un site Spark

> Gabarit canonique. Chaque dossier projet de site en a une **instance** (créée par `projet-site/init-projet.sh`) :
> elle renvoie ici et n'ajoute que ce qui est propre au site (hôtes, accès au serveur, pièges locaux). Ne pas
> recopier ce fichier dans l'instance : une copie dérive. Une leçon qui vaut pour tous les sites remonte ici par PR.

## Ce qu'est Spark

Un **side-stack** : un petit serveur (Mac mini ou Linux) posé à côté des systèmes de l'entreprise, qui les fait
parler entre eux sans rien remplacer. **La source de vérité business reste le système métier** (CRM, ERP, Sheets,
facturation…). La base `spark` (Postgres) est un staging, ou la source d'une donnée qui n'existait nulle part
avant. n8n est le pont contrôlé vers les systèmes métier ; les écrans sont des pages statiques qui appellent n8n.

| Terme | Sens |
|---|---|
| **Spark** | la méthode et le kit (`spark-kit` pour l'infra, ce dépôt pour la méthode), pas un site |
| **Site** | un déploiement : 1 serveur, 1 entreprise, 1 domaine, 1 dossier projet |
| **Hôte n8n / hôte apps** | `SPARK_N8N_HOST` (éditeur) et `SPARK_APP_HOST` (apps à `/<app>/`, webhooks à `/webhook/…`) |

## Méthode

1. **Cycle** : discovery → fiche-logiciel (`ingest-legacy-docs.md`) → PRD (`prd-template.md`) → réalisation →
   script `validate-*.sh` = définition du « fini ». Détail : skill `spark-poc-method`.
2. **Analyse d'impact avant toute évolution d'un site en prod**, même pour un outil « neuf » (PRD §8bis) : chaque
   élément touché est classé ✅ / ⚠️ / ⛔ / 🔁 avec sa source ; un conflit est une question à l'owner, jamais une
   correction implicite. Elle dit aussi s'il faut amender un PRD ou en ouvrir un.
3. **Critères d'acceptation = assertions** d'un script nommé (PRD §5.3), nominal et refus, tous verts avant `live`.
4. **Non-régression** : toute sortie existante qui doit rester identique (export, écran, rapport) a un banc
   avant/après dans l'ordre de mise en prod (PRD §9.4).
5. **Branche ou worktree** pour tout changement de code ; jamais de `checkout` dans un dossier servi par la prod.
6. **Déploiement prod = confirmation humaine explicite**, par le mécanisme défini dans l'instance du site.
   Sauvegarder l'état (export du workflow, migration SQL) avant, et savoir revenir en arrière.
7. **Leçons** : bloc daté dans `LESSONS-LEARNED.md` du site ; si elle vaut pour tous les sites, PR ici.

## Skills — les charger avant d'écrire

| Avant de… | Skill |
|---|---|
| créer ou modifier une table, une migration SQL, un workflow n8n qui lit/écrit la base `spark` | `spark-postgres-patterns` **et** `spark-n8n-pseudo-api` |
| toucher une page front (hôte apps) | `spark-frontend-patterns` |
| toucher compose, Caddy, tunnel, secrets, ou diagnostiquer un conteneur | `spark-stack-ops` |
| cadrer un POC, écrire une fiche ou un PRD | `spark-poc-method` |
| configurer un node, écrire une expression ou un Code node n8n | les skills `n8n-*` (installées à part, facultatives) |

Pourquoi : le détail des pièges vit dans ces skills (versionnées dans `skills/`), pas ici.

## Les pièges silencieux

Ils échouent **sans erreur**. Le reste est dans les skills.

- **Valeurs découpées par la virgule** : dans le node Postgres, `queryReplacement` écrit comme une chaîne
  `={{ $json.a }},{{ $json.b }}` se découpe aux virgules — une valeur qui contient une virgule décale tous les
  paramètres. Toujours un tableau : `={{ [$json.a, $json.b] }}`, et des `$1, $2` dans la requête.
- **Zéro ligne = zéro item** : une requête qui ne renvoie rien arrête la branche sans erreur ; le webhook répond
  vide. Activer « Always Output Data » là où l'absence est un cas normal, et le tester.
- **Une requête par item** : un node Postgres s'exécute une fois par item entrant ; 500 items = 500 requêtes.
  Regrouper (`unnest`, `= ANY($1)`, un `INSERT … SELECT`) ; côté front, parallélisme borné (6) et jamais une
  requête par ligne affichée.
- **Délai de requête** : `app_rw` et `app_ro` ont un `statement_timeout` ; une requête lente échoue au bout du
  délai au lieu de bloquer. Index et pagination, jamais un `SELECT *` sur une table qui grossit.
- **Branches parallèles n8n (W9)** : le fan-in rend `undefined` au hasard → tout en chaîne séquentielle.

## Accès au site

- **Tout passe par `bin/spark`** dans le dossier projet (`bin/spark --help`) : `n8n` (API publique de n8n via
  `infra/scripts/n8n-api.sh` du serveur), `sql` (migrations en `spark_owner`), `sql-ro` (lecture en `app_ro`),
  `app` (publier une page), `webhook` (appel local), `check`, `smoke`. Le dossier projet ne contient aucun secret.
- **n8n** : patcher = GET → modifier le JSON avec des assertions sur l'état de départ → PUT. Un changement de
  graphe (nodes, connexions) exige `deactivate` puis `activate`.
- **Base `spark`** : le schéma change par une migration numérotée (`sql/NNN-*.sql`, rejouable) appliquée en
  `spark_owner` ; les workflows lisent et écrivent avec les credentials `spark-app-rw` / `spark-app-ro`, jamais en
  `postgres`. Les tables créées par `spark_owner` sont accessibles aux deux rôles sans `GRANT`.
- **Pas de MCP** (n8n ni base) : retiré du kit (pont stdio fragile, conteneurs orphelins).
- **Derrière Cloudflare Access** : les scripts passent par le Caddy local (`bin/spark webhook`), les fronts
  appellent les webhooks en **relatif** (même hôte). Un appel à l'URL publique sans session prend un `302`.
  Détail : `docs/cf-access.md`.

## Règles non négociables

- Aucun secret dans le dossier projet ; ne jamais lire ni afficher le `.env` du serveur ni un jeton
  (`N8N_API_KEY`, `N8N_ENCRYPTION_KEY`, mots de passe des rôles, clés métier). Secrets métier → credentials n8n.
- Ce dépôt et `spark-kit` sont **publics** : aucun nom de client, de personne ni de donnée réelle.
- Chaque hôte derrière Cloudflare Access, Caddy lié à `127.0.0.1`. Détail : `spark-kit/SECURITY.md`.

## Où trouver quoi

| Besoin | Fichier |
|---|---|
| Créer le dossier projet d'un site | `projet-site/init-projet.sh` (`--help`) |
| Services, ports, structure, sizing | `docs/reference-stack.md` |
| Cloudflare Access, tunnel, Caddy | `docs/cf-access.md`, `docs/cloudflared.md`, `docs/caddy.md` |
| Catalogue des pièges n8n | `docs/pieges-n8n.md` (et les skills) |
| Installer un site | `GETTING-STARTED.md`, `spark-kit/INSTALL*.md` |
| Gabarits | `prd-template.md`, `ingest-legacy-docs.md` |
| Sécurité, incidents | `spark-kit/SECURITY.md`, `spark-kit/INCIDENTS.md` |
