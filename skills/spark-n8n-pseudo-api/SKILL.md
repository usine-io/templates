---
name: spark-n8n-pseudo-api
description: Construire un endpoint backend Spark = webhook n8n adossé à la base Postgres `spark` (pseudo-API derrière Caddy). Use when creating/editing an n8n webhook endpoint, designing a Spark backend route, wiring a front to the database via n8n, patching a workflow through the n8n API, or debugging "invalid syntax"/"Unmatched expression brackets" on a jsonBody, IF node validation errors, parallel-branch fan-in returning undefined, or webhook path params. Complète les skills `n8n-*` (qui couvrent un node isolé) par l'assemblage bout-en-bout.
metadata:
  spark:
    layer: backend
    source: spark-pitfalls-catalog (W1-W23, P1-P2)
    arch: "Caddy → n8n (pseudo-API) → Postgres (base spark)"
---

# n8n pseudo-API — patterns d'endpoint Spark

> L'architecture Spark : **Caddy** sert un front statique + reverse-proxy → **n8n** expose des webhooks qui orchestrent → **Postgres** (base `spark`) stocke.
> Un « endpoint » Spark = un workflow webhook. Cette skill explique comment **assembler** un endpoint correct du premier coup. Les skills `n8n-node-configuration` / `n8n-expression-syntax` couvrent un node isolé ; ici on couvre la **route entière**.
> Voir aussi `spark-postgres-patterns` pour la couche data (migrations, rôles, node Postgres, upserts, lots).

---

## 🚨 Le bug n°1 : jsonBody avec struct complexe (W3/W4/W22)

`={{ JSON.stringify({…}) }}` inline → **"invalid syntax"**. Et `={"fields": {"qty": {{ $json.x }}}}` → **"Unmatched expression brackets: 1 opening, 2 closing"** (les `{}` JSON sont confondus avec les `{{}}` d'expression). Vécu 5+ fois.

**Pattern systématique éprouvé** :

```
[Webhook] → [Code node "Prep"] → [HTTP Request]
```

1. **Code node "Prep"** prépare la string body en JS pur :
   ```js
   const body = JSON.stringify({ fields: { qty: $json.body.qty, nom: $json.body.nom } });
   return [{ json: { insert_body: body } }];
   ```
2. **HTTP Request** consomme la string toute prête :
   ```
   jsonBody = ={{ $json.insert_body }}
   ```

> **`={{ $json.X }}` marche systématiquement.** C'est l'imbrication d'objets dans l'expression qui casse, pas l'expression elle-même.
> **W4 (cas plat seulement)** : `={"id": {{ id }}, "fields": {"x": "y"}}` passe pour des structs **plates sans string interpolée**. Au moindre doute → Code node Prep.

---

## Entrée du webhook (W1)

- POST : données dans **`$json.body.X`**.
- GET : query params dans **`$json.query.X`**.
- Jamais `$json.X` direct.
- **W19 — 🚨 pas de path params `:varname`** : `api/grades/:slug/mapping` est enregistré **littéralement** (tout autre URL → 404). Testé n8n 2.51.1. Workaround : `?slug=X` (query) ou body. (Re-tester en 2.56+.)

## Validation & erreurs (W10)

```js
// Dans un Code node : un rejet de validation doit faire un VRAI 500
if (!$json.body.motif) {
  throw new Error("motif requis");        // ✅ → HTTP 500 automatique
}
// ❌ return [{json:{_error:"…"}}]  → CONTINUE la chaîne et casse plus loin
```

## Jamais de branches parallèles (W9)

n8n CE n'a **pas** de merge/wait fiable. Un Code node "Build Response" en aval de branches parallèles s'exécute **avant** que les branches aient fini → `$('NodeName').first().json` = `undefined`.

➡️ Tout en **chaîne séquentielle** : `Fetch A → Fetch B → Fetch C → Build Response`. Légèrement plus lent, 100 % fiable.

**W24 — 🚨 un node qui renvoie 0 item ARRÊTE la chaîne** : les nodes suivants ne s'exécutent pas, `Respond` compris → le webhook répond **200 avec un corps vide**, sans erreur nulle part. C'est le piège qui pousse à remettre des IF (et donc du fan-in, W9). Un node Postgres dont la requête ne renvoie aucune ligne produit 0 item : option *Always Output Data* quand l'absence est un cas normal. ➡️ Dans une chaîne linéaire, un Code node conditionnel doit **toujours émettre ≥ 1 item** : à défaut de travail, un **no-op inoffensif** (typiquement un GET `?fields=Id` sur le record déjà connu). Une ligne de commentaire suffit à ce que le prochain lecteur ne le « simplifie » pas.

```js
// rien à faire, mais la chaîne doit rester vivante (un node à 0 item tue le Respond)
if (!aFaire.length) {
  return [{ json: { noop: true } }];   // les nodes suivants testent $json.noop
}
```

## Pagination d'un HTTP node (W27/W28)

- **W27 — 🚨 un HTTP node paginé sort UN ITEM PAR PAGE** : le node suivant s'exécute une fois **par page** → duplication en aval (vécu : 84 entrées × 5 pages = 420 lignes d'export). Réflexes : le consommateur agrège TOUTES les pages (`$input.all().flatMap(p => p.json.records || [])`) et **déduplique par id** ; placer les fetchs multi-pages en **fin de chaîne** quand c'est possible ; dans l'URL d'un node situé APRÈS un node paginé, référencer `$('Prep')` **explicitement**, jamais `$json` (qui change à chaque item/page).
- **W28 — 🚨 un fetch « toute la table » NON paginé tronque en SILENCE au pageSize** : le jour où la table dépasse le cap, le dict bâti dessus ment — et une idempotence par clé naturelle (get-or-create, « existe déjà ? ») se met à créer des **doublons**. Si on choisit de ne pas paginer (légitime quand W27 mordrait la chaîne), poser une **garde bruyante** dans le consommateur : `if ((p.json.records || []).length >= PAGE_SIZE) throw new Error('fetch tronqué — paginer')`. 3 lignes, posées sur un fetch à 235/1000 rows — la bombe désamorcée avant d'exploser.

## IF node (W5/W21)

- **W5** : `conditions.options = {version:2, leftValue:"", caseSensitive:true, typeValidation:"strict"}` est **obligatoire** (la validation n8n refuse sinon).
- **W21** : en `typeValidation:"strict"` + operator `string`, un `leftValue` numérique (ex. un id) → "Wrong type: '4' is a number…". Forcer en string : `={{ $json.x ? 'yes' : '' }}` ou `.toString()`.

## Method dynamique (upserts) (W17/W20)

```
method = ={{ $json.mode === 'insert' ? 'POST' : 'PATCH' }}
```
**W20** : fonctionne au runtime.

### Le pattern qui en découle : « un item = un appel » (W17 poussé au bout)

Si `method`, `url` **et** `jsonBody` sont tous des expressions, **un seul** node HTTP exécute une **séquence d'appels hétérogènes** — un par item d'entrée. Un Code node en amont décide de la liste des appels ; le node HTTP ne fait que dérouler.

```js
// Code "Prep" : 1 item = 1 appel. Ordre garanti, un item de sortie par item d'entrée.
return calls.map(c => ({ json: c }));   // {quoi, method, url, body}
```
```
method = ={{ $json.method }}   url = ={{ $json.url }}   jsonBody = ={{ $json.body }}
```

Ça remplace des cascades d'IF (donc du fan-in W9) pour tout endpoint qui enchaîne des appels de natures différentes vers une API externe (système métier), dans une seule chaîne linéaire. Vers la base `spark`, préférer une seule requête SQL (CTE, `unnest`) : voir `spark-postgres-patterns`. Quand une étape dépend du **retour** de la précédente (id d'insert), faire **deux tours** : `Prep → Appels tour 1 → Prep tour 2 → Appels tour 2`. ⚠️ Le remapping entre tours se fait **par index** (le node HTTP rend un item de sortie par item d'entrée, dans l'ordre) : vérifier `sorties.length === entrées.length` et **`throw`** sinon — un lien posé sur le mauvais parent ne se voit jamais.

---


## Conflit d'unicité & corrélation d'erreurs (W29/W30)

- **W29 — conflit d'unicité : laisser la base trancher.** Ne pas pré-checker (`Find → IF → Insert` garde la course entre deux exécutions). Avec une contrainte `UNIQUE` sur la référence métier : `INSERT … ON CONFLICT (ref) DO UPDATE SET … RETURNING id, (xmax = 0) AS created` — une requête, rejouable, et `created` dit si la ligne est nouvelle. Si un attribut demandé diverge de la ligne existante, **throw** (jamais de rattachement silencieux au mauvais parent).

  Variante webhook encaissé (Respond early, re-livraisons possibles) : `ON CONFLICT DO NOTHING RETURNING id` → 0 ligne pour le perdant d'une course ; un Code node « Guard Conflit » qui `return []` dans ce cas (le gagnant déroule la suite). ⚠️ le `return []` est un W24 assumé : le commenter pour que personne ne le « répare ».

- **W30 — `$execution.id` : corrélation exacte fiche de suivi ↔ errorWorkflow.** Un GET status qui « croise » la table d'erreurs par `workflow_name` + fenêtre temporelle attribue le crash d'un run à un AUTRE run du même workflow (deux imports concurrents → le vivant est marqué mort). Fix en 2 lignes : le workflow stampe `execution_id: String($execution.id)` sur sa fiche de suivi dès le démarrage ; le status filtre `WHERE execution_id = $1` (celui de la fiche) — l'errorWorkflow stocke déjà l'execution_id du run planté. Fiche legacy sans le champ → sentinelle qui ne matche rien (jamais un filtre large en repli). `$execution.id` est disponible dans tout Code node (vérifié n8n 2.x via workflow jetable).

## Base `spark` depuis n8n (W6/W7/W8)

- **Node Postgres**, credential `spark-app-rw` (écriture) ou `spark-app-ro` (lecture), opération *Execute Query* avec paramètres en **tableau** (`={{ [$json.a, $json.b] }}`). Détail et pièges : `spark-postgres-patterns`.
- Jamais le superutilisateur `postgres` dans un workflow ; jamais de DDL dans un workflow (migration en `spark_owner`).
- **URL interne** (W8) pour tout appel HTTP entre services : `http://n8n:5678/…` (réseau Docker), **jamais** l'URL publique (qui passe par Cloudflare Access → 302).

## Workflow → workflow comme building blocks (W23)

Un workflow public peut en appeler un autre via HTTP standard sur le réseau interne :

```
HTTP Request → http://n8n:5678/webhook/api/wms/piece/transfer
```

Plus simple que le node `Execute Workflow`, transparent au runtime, permet de réutiliser des endpoints comme briques (`/picking/assign` → `/piece/transfer` ; `/reparation/valider-panne` → `/mouvement-stock`). Latence +~100 ms/hop, acceptable en POC.

---

## Patterns d'architecture (P1/P2)

- **P1 — l'atomicité est dans la base** : une opération multi-tables (commande + lignes, picking + mouvement) = **une** requête SQL (CTE `WITH … INSERT … RETURNING`) ou un lot en transaction dans le node Postgres. Plus de N appels séquentiels côté front : un échec au milieu ne laisse pas d'état partiel.
- **P2 — les jointures sont en SQL** : un écran qui affiche des libellés de tables liées lit une **vue** (`SELECT … FROM vue_xxx`), pas une cascade d'appels. Le front fait un appel par écran, pas un par ligne.

---

## Agir sur n8n par l'API REST v1 — méthode principale (W13, W18, W25/W26)

Le canal des sites Spark est l'**API REST v1** de n8n (`/api/v1`), appelée par **`bin/spark n8n …`** depuis le dossier projet (qui lance `infra/scripts/n8n-api.sh` sur le serveur : Caddy local, pas de Cloudflare Access, clé `N8N_API_KEY` jamais affichée). Exemples : `bin/spark n8n get workflows/<id>`, `bin/spark n8n put workflows/<id> fichier.json`, `bin/spark n8n post workflows/<id>/activate`.

- **Copier un pattern existant** : `GET /api/v1/workflows/<id>` → JSON complet (nodes, connections, settings).
- **Créer** : `POST /api/v1/workflows` `{name, nodes, connections, settings}` puis `POST /api/v1/workflows/<id>/activate`.
- **Patcher** : sauvegarder (`GET` → fichier) → modifier le JSON en Python **avec assertions sur l'état de départ** → `PUT /api/v1/workflows/<id>` `{name, nodes, connections, settings}` (**W13** : `name` obligatoire, sinon 422). Un changement de **graphe** exige `POST /deactivate` puis `POST /activate` (W25).
- **W18** : un PUT qui ne change que des **paramètres** est actif **immédiatement** (pas de reload webhook) — mais pas un changement de graphe (W25).
- **Débugger une erreur** : `GET /api/v1/executions?workflowId=<id>&status=error` puis `GET /api/v1/executions/<id>?includeData=true` → payload + erreur node par node. **Outil n°1.**
- **Valider** : l'API ne contrôle que la forme du payload, pas la configuration des nodes — la validation, c'est l'activation (une erreur de structure y remonte) puis un appel réel du webhook + lecture de l'exécution. Les skills `n8n-validation-expert` / `n8n-node-configuration` restent la référence pour la structure attendue des nodes.

### Patcher un workflow ACTIF (W25/W26)

On patche en `GET → modifier le JSON en Python → PUT {name, nodes, connections, settings}`. Deux pièges qui coûtent chacun une demi-heure, et le second a mis un endpoint de production par terre.

- **W25 — 🚨 un PUT qui change le GRAPHE n'est PAS pris en compte par l'instance active.** W18 (« actif immédiatement ») ne vaut que pour un changement de **paramètres**. Dès qu'on **ajoute des nodes ou des connexions**, l'instance active continue de servir **l'ancien graphe** : le GET de contrôle montre bien les nouveaux nodes et les bonnes connexions, mais l'exécution n'en enchaîne que les anciens — on croit à un bug de son propre code. ➡️ **`POST /activate` après `POST /deactivate`** à chaque changement de graphe. À mettre dans le script de patch, pas dans la tête.
- **W26 — 🚨 un node créé par l'API sans objet `credentials` part en `Credentials not found` au runtime.** Les paramètres d'authentification (`authentication`, `nodeCredentialType`) ne suffisent pas : l'objet `credentials` est un champ **à part**, absent par défaut, et le workflow paraît parfait à la relecture API. ➡️ Toujours le poser, avec l'id réel : `"credentials": {"postgres": {"id": "<id>", "name": "spark-app-rw"}}` (ou recopié d'un node voisin qui marche).

- **L'assertion post-PUT doit viser le CHAMP précis, pas le JSON entier** : `assert 'X' not in json.dumps(nodes)` échoue à tort si le **commentaire** posé par le patch mentionne X — vécu deux fois dans le même script. Asserter sur `node['parameters']['url']` ou le `jsCode` du node visé. Même classe de piège pour un **auditeur d'URLs** : parser les *expressions* (`={{ … }}`), pas la string brute — une regex qui tronque à la première quote a rendu ~50 % de faux positifs « fetch non borné » (les `where={{ encodeURIComponent(…) }}` invisibles).

**Le garde-fou qui rend ces deux pièges bénins** : sauvegarder le workflow (`GET` → fichier) **avant** le patch, et écrire le script de patch avec des **assertions sur l'état de départ** (nom du workflow, présence des nodes attendus, code exact des Code nodes touchés, connexions attendues) — puis `--dry-run` par défaut, `--execute` explicite. Un patch qui échoue bruyamment sur un état inattendu vaut mieux qu'un patch qui « marche » sur un workflow qui a bougé. Restaurer = un PUT du fichier de sauvegarde.

---

## Squelette d'un endpoint d'écriture type

```
[Webhook POST /api/wms/commande]
        │  $json.body.{…}
        ▼
[Code "Validate"]   throw Error si invalide (W10)
        ▼
[Postgres "Write"]  credential spark-app-rw, Execute Query :
        │          WITH c AS (INSERT INTO commande (client_id, ref) VALUES ($1, $2)
        │                     ON CONFLICT (ref) DO UPDATE SET client_id = EXCLUDED.client_id RETURNING id)
        │          INSERT INTO ligne (commande_id, article, qte) SELECT c.id, a, q
        │            FROM c, unnest($3::text[], $4::int[]) AS t(a, q) RETURNING commande_id
        │          Query Parameters = ={{ [$json.body.client_id, $json.body.ref, $json.articles, $json.qtes] }}
        ▼
[Code "Build Response"]   séquentiel, pas de parallèle (W9)
```

> Charger **aussi** `spark-postgres-patterns` avant de construire : paramètres en tableau, zéro ligne = zéro item, une requête par item, upsert par contrainte `UNIQUE`.
