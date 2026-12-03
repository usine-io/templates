# Crash Test — Premier jour avec Spark

> La stack tourne, le tunnel est ouvert. Est-ce que ça marche vraiment ? Et surtout : comment construire ton premier truc utile ?
>
> Ce guide se fait **entièrement avec Claude Code**, lancé dans le dossier projet du site. Tu décris ce que tu veux. Claude passe par `bin/spark` (workflows n8n, SQL, publication des pages).

---

## Avant de commencer

- [ ] Dossier projet créé (`projet-site/init-projet.sh`, voir [GETTING-STARTED.md](../GETTING-STARTED.md))
- [ ] Credentials n8n `spark-app-rw` et `spark-app-ro` créées
- [ ] `bin/spark check` sans `FAIL`
- [ ] `bin/spark smoke` : `OK`

Le smoke test automatique prouve la plomberie de base (webhook, n8n, Postgres, relecture). L'étape A ci-dessous la refait **à la main**, avec trois routes et des tables que tu vois, pour comprendre ce que Claude construit.

---

## Étape A — Les 3 routes fondamentales

| # | Route | Ce qu'on prouve |
|---|-------|-----------------|
| **R1** | n8n → Postgres (écriture) | n8n crée des lignes avec le credential `spark-app-rw` |
| **R2** | n8n → n8n (chaînage) | un workflow en déclenche un autre par webhook interne |
| **R3** | n8n → Postgres (lecture) | n8n relit une ligne et la filtre |

Un « ping » entre dans n8n et s'écrit en base. Le même workflow appelle un workflow « echo » qui relit le ping et écrit un écho.

```
   curl POST
       │
       ▼
  ┌──────────────┐    R1     ┌────────────┐
  │ _t_ping      │ ───────▸ │ _t_pings   │
  │ (webhook)    │          └────────────┘
  │   R2 : HTTP ─┼──────────────┐
  └──────────────┘              ▼
  ┌──────────────┐        ┌──────────────┐
  │ _t_echoes    │ ◀─ R1 ─│ _t_echo      │
  └──────────────┘        │ R3 : relit   │
                          │ le ping      │
                          └──────────────┘
```

**Critère de succès** : un seul `POST` produit 1 ligne dans `_t_pings` **et** 1 ligne dans `_t_echoes` avec le `ping_id` correspondant, en moins de 5 secondes.

### Prompt 1 — Créer les tables (migration SQL)

> Écris une migration `sql/001-smoke.sql` qui crée deux tables : `_t_pings` (`id` serial, `source` text, `payload` text, `cree` timestamptz par défaut maintenant) et `_t_echoes` (`id` serial, `ping_id` integer, `note` text, `cree` timestamptz par défaut maintenant). Applique-la avec `bin/spark sql`.

Le schéma se modifie **toujours** en `spark_owner`, par une migration SQL versionnée dans `sql/`. Le credential `spark-app-rw` n'a pas le droit de créer de table. Il lit et écrit sur celles que `spark_owner` a créées : les droits sont donnés automatiquement. Vérifie : `bin/spark sql-ro "SELECT count(*) FROM _t_pings"`.

### Prompt 2 — Créer le workflow « ping »

> Crée un workflow n8n `[SMOKE] _t_ping`, avec les workflows versionnés dans `workflows/` :
>
> 1. **Webhook** POST, chemin `_t_ping`, réponse du dernier nœud.
> 2. **Postgres « Insert ping »** (credential `spark-app-rw`) : `INSERT INTO _t_pings (source, payload) VALUES ('smoke-test', $1) RETURNING id`, avec `$1` = le corps JSON reçu sérialisé (R1).
> 3. **HTTP Request « Call echo »** : POST vers `http://n8n:5678/webhook/_t_echo`, corps `{"ping_id": <id inséré>}` (R2).
>
> Crée-le et publie-le avec `bin/spark n8n`.

Le corps de la requête est préparé dans un nœud Code, puis passé au nœud HTTP par une expression simple (`={{ $json.body }}`). Évite le JSON imbriqué dans une expression (piège W1 de [`docs/pieges-n8n.md`](../docs/pieges-n8n.md)). Le chaînage passe par l'URL interne `n8n:5678`, jamais par l'URL publique.

### Prompt 3 — Créer le workflow « echo »

> Crée `[SMOKE] _t_echo` :
>
> 1. **Webhook** POST, chemin `_t_echo`.
> 2. **Postgres « Read ping »** (R3, credential `spark-app-ro`) : `SELECT id, payload FROM _t_pings WHERE id = $1`, avec `$1` = `ping_id` reçu.
> 3. **Postgres « Insert echo »** (R1, credential `spark-app-rw`) : `INSERT INTO _t_echoes (ping_id, note) VALUES ($1, $2)`.
>
> Publie-le. Publie `_t_echo` **avant** `_t_ping`.

### Prompt 4 — Tester

> Appelle le webhook `_t_ping` avec `{"test": "premier ping"}` (`bin/spark webhook`). Vérifie ensuite avec `bin/spark sql-ro` qu'une ligne est apparue dans `_t_pings` et une dans `_t_echoes` avec le bon `ping_id`. Dis-moi si les 3 routes sont validées.

### Ça ne marche pas ?

| Symptôme | Cause probable | Solution |
|----------|---------------|----------|
| `bin/spark webhook` renvoie vide ou `404` | Workflow non publié, ou publié dans le mauvais ordre | Publier `_t_echo`, puis `_t_ping` (`bin/spark n8n post workflows/<id>/activate`) |
| `permission denied for table` | Table créée par un autre rôle que `spark_owner` | Recréer la table par `bin/spark sql` |
| `permission denied` à l'écriture avec `app_ro` | Mauvais credential sur le nœud | Écriture : `spark-app-rw`. Lecture seule : `spark-app-ro` |
| R2 : l'écho n'arrive jamais | URL du « Call echo » incorrecte | `http://n8n:5678/webhook/_t_echo` (nom Docker interne) |
| Expression « invalid syntax » | JSON construit dans l'expression | Le préparer dans un nœud Code (W1) |
| Tout échoue | Outillage non joignable | `bin/spark check` dit quoi corriger |

### Nettoyer

> Supprime les deux workflows `_t_*` et les deux tables `_t_pings` / `_t_echoes` (migration `sql/002-nettoyage-smoke.sql`). Note dans LESSONS-LEARNED.md ce qui a marché.

---

## Étape B — Ton premier use case : de l'idée au prototype

Maintenant c'est toi qui décides ce qu'on construit. L'exemple est un mini-CRM (prospects et relances), mais le processus est le même pour un suivi de stock, des tickets SAV ou un planning d'atelier.

### B.1 — Exprimer ton besoin

Le prompt le plus important. Pas de jargon : ton besoin, comme à un collègue.

> /plan
>
> Je veux un outil pour suivre mes prospects et mes relances. On est 3 commerciaux. Aujourd'hui tout est dans un tableur partagé et on oublie de rappeler les gens.
>
> Je veux pouvoir :
> - voir tous les prospects et où ils en sont
> - enregistrer une relance (appel, email, rendez-vous) depuis une page simple
> - voir un tableau de bord : deals en cours et relances de la semaine
>
> C'est un prototype. Données fictives pour commencer.

`/plan` demande à Claude de **proposer avant de coder**. Il va :

1. proposer un schéma de tables Postgres (entités, relations) ;
2. identifier les opérations qui passent par un workflow n8n (toutes, puisque le front ne parle jamais à la base) ;
3. proposer les écrans : pages statiques dans `apps/<nom>/` ;
4. te soumettre le plan.

**À vérifier dans le plan** :

- [ ] Les tables couvrent ton besoin, pas plus
- [ ] Les relations ont du sens (un contact appartient à une entreprise)
- [ ] Le schéma est livré en migrations SQL dans `sql/`
- [ ] Le périmètre est réaliste (pas de multi-auth, pas d'import legacy, pas de notifications)

Si quelque chose ne va pas, dis-le : « Je n'ai pas besoin de la table Activités pour l'instant. »

### B.2 — Claude implémente

1. **Tables** : migrations dans `sql/`, appliquées par `bin/spark sql` (rôle `spark_owner`).
2. **Données fictives** : « mets 5 entreprises et une dizaine de contacts », dans une migration à part.
3. **Workflows n8n** : un webhook par action (lister, créer une relance, chiffres du tableau de bord). Écriture avec le credential `spark-app-rw`, lecture avec `spark-app-ro`. Workflows exportés dans `workflows/`.
4. **Front** : pages HTML dans `apps/crm/`, publiées par `bin/spark app crm`, servies à `https://<hôte app>/crm/`.

Règle pour le front : les appels aux webhooks se font en **chemin relatif** (`/webhook/crm-relances`), même origine que la page. Jamais l'URL absolue d'un autre sous-domaine : elle casse dès que Cloudflare Access protège le site.

Surveille ce que Claude crée. Si quelque chose te surprend, demande pourquoi.

| Situation | Bon outil |
|-----------|-----------|
| Saisie simple, une table | Page statique + un webhook n8n qui insère |
| Saisie sur plusieurs tables, effets de bord | Un seul workflow, une transaction |
| Lecture, filtres, tris | Webhook n8n en lecture seule (`spark-app-ro`) |
| Tableau de bord, chiffres croisés | Page HTML + webhook qui renvoie les agrégats |

### B.3 — Tester

> Teste le prototype : la page `/crm/` charge, le formulaire de relance écrit dans la bonne table (relis avec `bin/spark sql-ro`), le tableau de bord affiche des chiffres cohérents. Dis-moi ce qui marche et ce qui ne marche pas.

### B.4 — Documenter ce qu'on a appris

> Écris dans LESSONS-LEARNED.md : ce qu'on a construit (schéma, workflows, pages), ce qui a marché du premier coup, ce qui a cassé et comment on l'a corrigé, les décisions prises et pourquoi.

---

## Et après ?

### Ajouter des fonctionnalités

> /plan
>
> Le mini-CRM marche. Ajoute une alerte : quand une relance a plus de 3 jours de retard, envoie un email au commercial assigné.

### Connecter un logiciel existant

1. **Trouve la doc API** du logiciel.
2. **Crée le credential** dans n8n (`Settings > Credentials`). La clé vit là, pas dans un fichier.
3. **Dis à Claude** : « Voici la doc : [lien]. J'ai créé le credential "MonLogiciel API". Crée un workflow qui récupère les données du jour et les écrit dans la base `spark`. »

Le guide complet est dans [`BIENVENUE.md`](../BIENVENUE.md#connecter-une-api-externe). Pour un branchement plus lourd : [`ingest-legacy-docs.md`](../ingest-legacy-docs.md) puis [`prd-template.md`](../prd-template.md).

### Recommencer avec ton vrai besoin

Le CRM était un exercice. Reprends B.1 avec ton vrai besoin.

---

## Résumé des prompts clés

| Étape | Prompt | Ce que Claude fait |
|-------|--------|--------------------|
| A.1 | « Écris la migration des tables de test » | `sql/001-smoke.sql` appliqué par `bin/spark sql` |
| A.2 | « Crée le workflow ping » | Webhook, insert (R1), appel de l'echo (R2) |
| A.3 | « Crée le workflow echo » | Webhook, lecture (R3), insert (R1) |
| A.4 | « Teste » | `bin/spark webhook` puis `bin/spark sql-ro` |
| **B.1** | **« /plan — je veux un outil pour… »** | **Plan d'architecture (le plus important)** |
| B.2 | *(Claude exécute le plan validé)* | Migrations, données fictives, workflows, pages |
| B.3 | « Teste le prototype » | Validation de bout en bout |
| B.4 | « Documente dans LESSONS-LEARNED » | Capitalisation |

Plus tu décris ton besoin en termes métier, mieux Claude conçoit l'architecture. Tu n'as pas besoin de savoir ce qu'est un webhook : c'est le travail de Claude.
