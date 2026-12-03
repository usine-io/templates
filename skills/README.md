# Skills Spark

Skills Claude Code **propres au kit Spark** — la couche empirique et architecturale du combo `Postgres + n8n + Caddy + Cloudflare`. Elles **complètent** (ne remplacent pas) les skills tierces génériques `n8n-*`, facultatives.

> Pourquoi des skills et pas seulement de la doc : une skill se charge **par trigger** pendant le build et est **versionnée dans le kit**, donc transférable à tout nouveau site ; les `docs/*.md` ne s'ouvrent pas spontanément.

## 1. Socle générique (skills tierces `n8n-*`, facultatives)

Référence des nodes n8n, **générique** (pas propre à Spark) : configuration des nodes, expressions, Code nodes, validation. Elles s'installent à part, depuis leur dépôt d'origine ; le kit fonctionne sans elles.

## 2. Couche Spark (ce répertoire)

| Skill | Couche | Quand elle se déclenche |
|-------|--------|-------------------------|
| `spark-postgres-patterns` | data | table, migration SQL, rôles, workflow qui lit/écrit la base `spark`, upsert, lots, pagination, debug zéro item / paramètres décalés / timeout |
| `spark-n8n-pseudo-api` | backend | créer/éditer un endpoint webhook n8n adossé à la base, patcher un workflow par l'API, debug jsonBody/IF/parallèle |
| `spark-frontend-patterns` | frontend | créer/éditer une page front, câbler un front aux webhooks, debug bouton inerte / 302 CF / JS périmé |
| `spark-stack-ops` | ops | compose/Caddyfile/volumes, tunnel, secrets, sizing Colima, diagnostic container |
| `spark-poc-method` | méthode | cadrer un POC, écrire une fiche/PRD, choisir une approche d'intégration, décider s'il faut un écran |

Contenu source : pièges vécus sur les sites (W/C/F/P), bilans de PRD (`LESSONS-LEARNED`) et `docs/*.md`.

**Articulation** : le socle dit *comment marche l'API/le node* ; la couche Spark dit *quel piège t'attend et comment assembler*. En build, charger d'abord les 2 skills Spark P1 (cf. Règle d'or du `CLAUDE.md`), elles renvoient vers le socle au besoin.

## Backlog

Les 5 skills proposées sont livrées. Pistes d'enrichissement futur : `spark-zpl-labels` (gabarits ZPL + impression), `spark-external-connectors` (logiciels de diagnostic, catalogues fournisseurs, une fois les connecteurs stabilisés).

## Installation

Les skills Spark sont embarquées dans ce répertoire ; les skills `n8n-*`, facultatives, s'installent à part. Installation en une commande (une fois par poste) :

```bash
cd <chemin du depot templates>/skills
cp -R spark-* ~/.claude/skills/
```

Vérifier : au démarrage d'une session Claude Code dans un dossier projet de site, `spark-postgres-patterns` et `spark-n8n-pseudo-api` apparaissent dans la liste des skills.

## Convention

Une skill Spark = un dossier `spark-<sujet>/` avec un `SKILL.md` (frontmatter `name` + `description`-trigger). Elle porte des **patterns confirmés et généralisables** — pas des incidents ponctuels (→ `spark-kit/INCIDENTS.md`) ni la référence API brute (→ skills `n8n-*`, documentation officielle). Tout nouveau piège transverse se promeut ici **et** dans `INCIDENTS.md`.
