# Bienvenue, builder

> Tu as installe la stack Spark ([spark-kit](https://github.com/spark-kit/spark-kit)). Tu as fait le [crash-test](crash-test/). Maintenant : comment travailler au quotidien avec Spark et Claude Code.
>
> **Nouveau poste ou nouveau site ?** Avant le crash-test, suivre [GETTING-STARTED.md](GETTING-STARTED.md) (skills, dossier projet, credentials, `bin/spark check` et `bin/spark smoke`).

---

## Les 4 roles autour de Spark

Dans une petite structure, une seule personne peut cumuler les 4. Les casquettes restent distinctes.

| Role | Ce qu'il fait | Ce qu'il touche | Documentation |
|------|--------------|-----------------|---------------|
| **Admin / infra** | Installe le serveur, Docker, le tunnel Cloudflare. Gere le `.env`, les mises a jour, les sauvegardes. | Terminal, `docker compose`, fichiers de config, tunnel | [README spark-kit](https://github.com/spark-kit/spark-kit) (installation) |
| **Gestionnaire de credentials** | Configure les connexions aux logiciels metier (cles API, OAuth2) dans le coffre-fort n8n. | `<prefix>-n8n.<domain>` > Settings > Credentials | [§ Connecter une API externe](#connecter-une-api-externe) |
| **Builder** | Concoit et construit les POCs avec Claude Code : tables Postgres, workflows n8n, pages HTML. Ecrit les PRD, documente les lecons. | Claude Code (`bin/spark`), n8n, base `spark`, dossier projet Git | Ce guide + [crash-test](crash-test/) |
| **Utilisateur final** | Utilise les outils construits : formulaires, ecrans, dashboards. Ne touche jamais a n8n. | l'hote `-app` uniquement | *(a creer : guide utilisateur)* |

### Qui accede a quoi

```
                n8n (editeur)     app (outils)     Terminal
Admin               ✓                 ✓               ✓
Credentials         ✓                 —               —
Builder             ✓                 ✓               ✓
Utilisateur         —                 ✓               —
```

**Regle cle** : l'utilisateur final ne va **jamais** sur l'editeur n8n. S'il a besoin de quelque chose, il le demande, le builder le construit. Cette separation garde la stack stable.

Il n'existe plus d'interface tableur pour parcourir les donnees sans developpeur. Si le besoin se confirme, une interface de ce genre (par exemple Mathesar) pourra etre ajoutee plus tard, en option.

---

## Ou tu travailles

Chaque site a **son propre dossier projet**, cree par `projet-site/init-projet.sh`. C'est la que tu lances Claude Code.

```
<site>/
├── CLAUDE.md              ← Claude Code le lit a l'ouverture
├── LESSONS-LEARNED.md     ← ce qui a casse, ce qu'on a appris
├── bin/spark              ← seul acces au serveur
├── .spark/site.env        ← mode d'acces, sans secret
├── workflows/             ← workflows n8n exportes
├── sql/                   ← migrations SQL (role spark_owner)
├── apps/<nom>/            ← fronts statiques, publies par bin/spark app
├── discovery/             ← fiches des logiciels etudies
└── prd/                   ← un PRD par POC
```

Les secrets restent sur le serveur. Le dossier projet n'en contient aucun.

---

## CLAUDE.md — le briefing agent

[`CLAUDE.md`](CLAUDE.md) est le guide que Claude Code lit en arrivant. Il decrit la stack, le vocabulaire, les principes de travail et les pieges connus. Dans chaque dossier projet, `init-projet.sh` en cree une instance avec les valeurs du site. Tu y ajoutes ensuite les specificites locales (logiciels connectes, conventions, contacts).

---

## Comment bosser avec Claude Code

### Demarre par /plan

Pour tout ce qui depasse un fix rapide :

```
/plan

Je veux creer un outil de suivi des commandes fournisseurs.
On recoit environ 20 commandes par semaine.
Aujourd'hui le suivi est dans un tableur que 3 personnes editent.
Je veux voir les commandes en retard et marquer les receptions.
```

Claude propose une architecture (tables, workflows, pages). Tu valides ou tu ajustes, puis il construit.

### L'outillage : `bin/spark`

| Besoin | Commande |
|---|---|
| Lire ou modifier n8n | `bin/spark n8n workflows`, `bin/spark n8n post workflows fichier.json` |
| Creer des tables | `bin/spark sql sql/001-xxx.sql` (role `spark_owner`) |
| Lire des donnees | `bin/spark sql-ro "SELECT ..."` |
| Publier un front | `bin/spark app <nom>` |
| Appeler un webhook | `bin/spark webhook <chemin> '{"a":1}'` |
| Controler | `bin/spark check`, `bin/spark smoke` |

Si Claude dit « je n'ai pas acces » : lance `bin/spark check`. Un `FAIL` indique quoi corriger.

### Charge les skills avant de construire

> Charge la skill `spark-stack-ops` et la skill `spark-n8n-pseudo-api`, puis propose le schema et les workflows.

Sans skills, Claude improvise et se trompe.

---

## Tips & tricks

### Formulaire statique ou workflow n8n

| Situation | Bon outil |
|-----------|-----------|
| Saisie mono-table, champs simples | Page statique dans `apps/` qui appelle un webhook n8n, avec le credential `spark-app-rw` |
| Saisie qui met a jour 2 tables ou plus | Un seul workflow n8n, dans une transaction |
| Validation metier | Workflow n8n : c'est lui qui controle ce qui entre |
| Lecture, tri, filtres | Workflow n8n avec le credential `spark-app-ro`, rendu par la page |
| Dashboard de chiffres calcules | Page HTML + webhook qui renvoie le resultat |

Le front ne parle jamais a Postgres. Il appelle toujours n8n, en chemin relatif (`/webhook/...`).

### Nommer les workflows

Convention : `[CATEGORIE] Description courte`.

```
[SYNC]    CRM → Postgres          synchronisation periodique
[WEBHOOK] Commande recue          declenchement externe
[API]     /log-activity           pseudo-API exposee
[ALERT]   Stock bas               notification
[SMOKE]   _t_ping                 test temporaire
```

### Secrets : qui va ou

| Secret | Ou | Pourquoi |
|--------|---|---------|
| Mots de passe Postgres, cles de chiffrement, `N8N_API_KEY` | `.env` du serveur | Secrets de la stack elle-meme. Jamais copies dans le dossier projet |
| Cles API des logiciels metier | **n8n Credentials** | Chiffrees par `N8N_ENCRYPTION_KEY` |

**Jamais** de secret metier dans un `.env` ni dans un fichier. Si Claude le propose, dis non.

### Connecter une API externe

1. **Trouve la doc API** du logiciel. Sans API, cherche un export CSV ou un webhook sortant.
2. **Obtiens les identifiants** : cle API, OAuth2 (client ID, secret, scope) ou jeton Bearer.
3. **Cree le credential dans n8n** : `Settings > Credentials > Add Credential`. Types courants : *Header Auth* (en-tete personnalise), *OAuth2*, *HTTP Basic Auth*, ou le connecteur natif du logiciel. Donne-lui un nom parlant (`Compta API Production`) : les workflows le referencent par nom.
4. **Demande a Claude de construire le workflow**, avec le lien de la doc et le nom du credential.

Ne demande jamais a Claude de stocker une cle dans un fichier ou dans le code d'un workflow.

### Les deux hotes

| Hote | Qui | Contenu |
|------|-----|---------|
| `<prefix>-n8n.<domain>` | Le builder uniquement | Editeur, API, executions |
| `<prefix>-app.<domain>` | Les equipes et les webhooks | Apps statiques (`/<app>/`) et webhooks n8n |

Les deux noms sont reglables cote serveur (`SPARK_N8N_HOST`, `SPARK_APP_HOST`). Les valeurs ci-dessus sont les defauts.

### Tester avant de livrer

> Teste le prototype : les pages chargent, les formulaires ecrivent dans les bonnes tables, le dashboard affiche des chiffres coherents.

Claude passe par `bin/spark webhook` et `bin/spark sql-ro`, puis rapporte.

### Documenter ce qu'on a appris

Apres chaque POC, meme un crash-test :

> Ajoute dans LESSONS-LEARNED.md : ce qu'on a construit, ce qui a marche, ce qui a casse, les decisions prises.

Claude relit ces notes au demarrage de chaque session.

---

## Pieges courants

Le catalogue complet est dans [docs/pieges-n8n.md](docs/pieges-n8n.md). Les plus frequents :

- **n8n derriere un tunnel** : sans `X-Forwarded-Proto https`, erreur « secure cookie ». Le Caddyfile du kit le pose.
- **Colima sans memoire** (macOS) : conteneurs qui redemarrent en boucle. Verifier avec `docker run --rm alpine free -h`.
- **Branches paralleles dans n8n** : peu fiables. Enchainer en sequence.
- **Pas de DDL depuis n8n** : `app_rw` ne cree pas de table. Le schema passe par une migration SQL en `spark_owner`.

---

## Quand tu es pret pour un vrai projet

1. **Decouverte** : comprendre l'entreprise (questionnaire d'onboarding).
2. **Documentation** : une fiche par logiciel a brancher, avec [`ingest-legacy-docs.md`](ingest-legacy-docs.md).
3. **Cadrage** : un PRD avec [`prd-template.md`](prd-template.md).
4. **Construction** : `/plan` dans Claude Code avec le PRD comme contexte.
