# Catalogue de pièges techniques — n8n / Docker / Caddy

> NocoDB est retiré du kit ; ses pièges sont dans l'historique git.
>
> Pièges indépendants du domaine métier, reproductibles sur tout déploiement Spark. Voir aussi `INCIDENTS.md` du kit (incidents détaillés avec commandes de diagnostic).

---

## Sommaire rapide

| Techno | Codes |
|--------|-------|
| n8n | W1–W15 (la numérotation garde des trous : codes retirés) |
| Docker | D1–D4 |
| Caddy | C1, C2, C4 |

---

## 1. n8n

### W1 — `JSON.stringify({...})` inline dans une expression → "invalid syntax"

**Symptôme** : expression `={{ JSON.stringify({id: x, fields: {status: 'X'}}) }}` dans un nœud HTTP Request → erreur n8n "invalid expression" ou "invalid syntax" à l'exécution.

**Cause** : n8n parse les expressions `{{ }}` avant de les évaluer, et la syntaxe complexe (accolades imbriquées, guillemets) entre en conflit avec le parseur.

**Solution** : préparer le body JSON dans un Code node intermédiaire (`Prep` ou `Set IDs`) :
```js
return [{json: {body: JSON.stringify({id: x, fields: {status: 'X'}})}}];
```
Puis référencer dans le nœud HTTP : `={{ $('Prep').first().json.body }}` en mode `jsonBody` ou via `rawBody`.

---

### W2 — Expression `={"fields": {"qty": {{ X }}}}` : "Unmatched expression brackets"

**Symptôme** : validation n8n ou exécution retourne "Unmatched expression brackets" pour une expression JSON template avec accolades mixtes.

**Cause** : le parseur n8n confond les accolades de l'objet JSON avec les délimiteurs d'expression `{{ }}`.

**Solution** : même que W1 — préparer l'objet entier en Code node, propager via Set, référencer par `={{ $json.body }}`.

---

### W3 — Branches parallèles + fan-in non déterministe

**Symptôme** : un Code node "Build Response" qui lit `$('BranchA').first().json` ET `$('BranchB').first().json` retourne `undefined` pour l'une des branches. L'ordre d'exécution des branches parallèles est imprévisible.

**Cause** : n8n Community Edition n'a pas de merge/wait fiable. Le nœud en aval peut s'exécuter avant que toutes les branches parallèles aient terminé.

**Solution** : restructurer en chaîne séquentielle stricte : `Fetch A → Fetch B → Fetch C → Build Response`. Légèrement plus lent, 100% fiable. Ne jamais architecturer un workflow n8n avec des branches parallèles quand un nœud en aval doit accéder aux résultats de toutes les branches.

---

### W4 — Code node sandboxé : pas de `fetch`, pas de `$helpers`

**Symptôme** : `fetch(...)` ou `$helpers.request(...)` dans un Code node → `ReferenceError: fetch is not defined` ou équivalent.

**Cause** : Le sandbox des Code nodes de n8n 2.x. Les appels HTTP sont interdits dans ce contexte.

**Solution** : tout appel HTTP externe doit passer par un nœud **HTTP Request** dédié, jamais dans un Code node. Le Code node n'est autorisé qu'à transformer des données déjà disponibles dans `$input`.

---

### W5 — `throw new Error()` obligatoire pour retourner HTTP 500

**Symptôme** : `return [{json: {_error: 'message'}}]` dans un Code node de validation → la chaîne continue à s'exécuter, le workflow retourne HTTP 200 avec un payload d'erreur.

**Cause** : retourner un objet JSON ne stoppe pas l'exécution du workflow. Seul `throw` interrompt la chaîne.

**Solution** : pour qu'un workflow retourne HTTP 500 sur validation invalide :
```js
throw new Error('Message d\'erreur explicite');
```

---

### W6 — IF node : `conditions.options` est obligatoire (structure stricte)

**Symptôme** : création d'un nœud IF (via l'API REST ou à la main dans le JSON) sans `conditions.options` → la validation n8n refuse, ou comportement imprévisible.

**Cause** : n8n 2.x exige une structure précise pour les options du nœud IF.

**Solution** : toujours inclure :
```json
"conditions": {
  "options": {
    "version": 2,
    "leftValue": "",
    "caseSensitive": true,
    "typeValidation": "strict"
  }
}
```

---

### W7 — IF node : opérateurs unaires (`notEmpty`, `empty`) exigent `singleValue: true`

**Symptôme** : opérateur `notEmpty` ou `empty` sur un IF node → erreur de validation ou l'opérateur ne se comporte pas comme attendu.

**Cause** : n8n 2.x récent exige `singleValue: true` pour les opérateurs unaires, et interdit `rightValue`.

**Solution** : pour les opérateurs unaires :
```json
{"operator": "notEmpty", "singleValue": true}
```
Sans `rightValue`.

---

### W8 — `typeValidation: "strict"` rejette un number là où un string est attendu

**Symptôme** : condition IF sur un champ numérique avec `typeValidation: "strict"` → la condition échoue même quand la valeur semble correcte.

**Cause** : en mode strict, n8n refuse la coercition de type. Un `number` n'est pas accepté là où un `string` est attendu.

**Solution** : utiliser `"loose"` + coercition explicite `String()` dans une expression si nécessaire. Ou s'assurer que les types correspondent strictement.

---

### W9 — Query params dans Webhook : `$json.query.X`, pas `$json.body.X`

**Symptôme** : accès à un query param via `$json.body.myParam` dans un nœud Webhook → `undefined`.

**Cause** : n8n sépare les query params du body. Les query params sont dans `$json.query`, le body POST dans `$json.body`.

**Solution** : `$json.query.X` pour les paramètres GET/query string, `$json.body.X` pour le body POST.

---

### W10 — Webhook v2/2.1 : les path params `:varname` sont pris littéralement

**Symptôme** : webhook configuré sur `/api/resource/:id` → n8n enregistre littéralement le chemin `/:id` au lieu de traiter `:id` comme un paramètre dynamique.

**Cause** : Certaines versions de n8n 2.x ne supporte pas les path params de style Express dans les webhooks.

**Solution** : utiliser des query params (`/api/resource?id=X`) ou passer l'ID dans le body POST. À re-tester sur les versions futures.

---

### W13 — PUT d'un workflow : `name` obligatoire

**Symptôme** : `PUT /api/v1/workflows/<id>` sans `name` → erreur 422 `request/body must have required property 'name'`.

**Cause** : l'API attend le nom du workflow dans le payload, même si on ne le modifie pas.

**Solution** : toujours envoyer `{name, nodes, connections, settings}` (repris du GET).

---

### W14 — Execute Workflow node : préférer HTTP interne pour les sub-workflows

**Symptôme** : le nœud "Execute Workflow" introduit une complexité de configuration (permissions, IDs) et rend les sous-workflows moins réutilisables.

**Cause** : les sous-workflows exposés en webhook interne (`http://n8n:5678/webhook/<path>`) sont plus simples, transparents au runtime, et peuvent être réutilisés comme building blocks par n'importe quel autre workflow.

**Solution** : exposer les sous-workflows atomiques en webhook POST sur un path interne (`/internal/...`), et les appeler via HTTP Request node. Latence ~100ms par hop acceptable en POC.

---

### W15 — Upgrade n8n : tester les workflows immédiatement après

**Symptôme** : après un upgrade n8n , des workflows qui fonctionnaient plantent sans raison apparente.

**Cause** : les upgrades n8n contiennent des breaking changes sur les nœuds IF (structure options), la validation de type, et le sandbox Code node.

**Solution** : ne jamais upgrader n8n ET changer le schéma de la base `spark` dans la même session. Tester les workflows immédiatement après un upgrade. Avoir un script E2E permet de détecter les régressions en quelques minutes.

---

## 2. Docker

### D1 — `mv` d'un dossier monté en bind mount ne propage pas dans le container

**Symptôme** : remplacement d'un dossier côté hôte par un `mv` + `mkdir` → le container continue à voir l'ancien inode. Les nouveaux fichiers dans le dossier recréé ne sont pas visibles.

**Cause** : Docker bind mount suit l'inode, pas le chemin. `mv` crée un nouvel inode, mais le container continue à pointer sur l'ancien.

**Solution** : après tout `mv` ou `rm -rf` + `mkdir` sur un dossier monté en bind, redémarrer le container :
```bash
docker compose restart <service>
```
L'ajout de fichiers dans un dossier dont l'inode n'a pas changé est OK sans restart.

---

### D2 — Colima sous-dimensionné : crashloop silencieux (exit 0, pas OOM)

**Symptôme** : containers en `Restarting (1)` en boucle ~60s, exit code 0 (pas 137), sans stack trace. n8n logs : `Last session crashed`. Postgres : `Connection timed out` puis `recovered`. `OOMKilled=false` partout.

**Cause** : la VM Colima manque de mémoire. Le kernel-OOM-killer cible les sous-processus enfants (runner n8n, client Postgres) plutôt que le container parent → exit 0 silencieux.

**Diagnostic rapide** :
```bash
docker run --rm alpine free -h
# Si "available" < 200 MB → c'est la mémoire
```

**Solution** :
```bash
colima stop
colima start --cpu 4 --memory 4  # 4 GiB sur host 8 GB ; 6 GiB sur host 16+ GB
```
Incompatible avec un LLM local concurrent (Ollama 7B ≈ 5 GB working set) sur un host 8 GB.

> Voir aussi `INCIDENTS.md` du kit.

---

### D3 — `init-db.sh` Postgres ne se rejoue pas après le 1er boot

**Symptôme** : régénération du `.env` après le 1er démarrage → les rôles Postgres gardent leurs anciens passwords. n8n ou les applications échouent à s'authentifier en boucle.

**Cause** : Le script d'init ne s'exécute que lorsque le volume `postgres_data` est vide (1er boot). Les boots suivants, le script est ignoré même si `.env` a changé.

**Solution** : toute rotation de password dans `.env` doit être accompagnée d'un `ALTER USER ... WITH ENCRYPTED PASSWORD ...` depuis l'intérieur du container Postgres (pour ne pas exposer le secret côté hôte) :
```bash
docker exec <postgres_container> bash -c \
  'printf "ALTER USER app_rw WITH ENCRYPTED PASSWORD '\''%s'\'';\n" "$APP_RW_PASSWORD" \
  | psql -U postgres -v ON_ERROR_STOP=1'
```

---

### D4 — Python `urllib` bloqué par Cloudflare (error 1010)

**Symptôme** : script Python utilisant `urllib` ou `requests` (User-Agent par défaut `Python-urllib/3.x`) → Cloudflare retourne HTTP 403 / error 1010 sur les URLs publiques protégées.

**Cause** : Cloudflare bloque les User-Agents génériques automatisés.

**Solution** : ajouter un User-Agent de navigateur :
```python
headers = {'User-Agent': 'Mozilla/5.0 (compatible; spark-script/1.0)'}
```

---

## 3. Caddy

### C1 — `mv` d'un dossier monté en bind : restart container nécessaire

**Symptôme** : déplacement d'un dossier servi par Caddy (ex: `mv front-old front-new`) → Caddy continue de pointer vers l'ancien inode, les nouvelles pages ne sont pas servies.

**Cause** : même root cause que D1 (bind mount + inode). Caddy est affecté comme tout container Docker.

**Solution** : `docker compose restart caddy` après tout `mv` d'un dossier servi.

---

### C2 — Ajout d'un volume dans docker compose : recréation du container nécessaire

**Symptôme** : ajout d'un nouveau `volumes:` sur le service Caddy dans `docker compose.yml` + `docker compose up -d caddy` → le volume n'est pas monté, les fichiers ne sont pas accessibles.

**Cause** : `docker compose up -d` sans `--force-recreate` ne recrée pas le container si sa définition de volumes a changé.

**Solution** : forcer la recréation du container Caddy après tout changement de volumes :
```bash
docker compose up -d --force-recreate caddy
```
Coupure ~3-5s sur tous les fronts. Prévenir les autres builders avant de lancer.

---

### C4 — Reverse proxy n8n via Caddy : ne pas exposer `/webhook-test/` en production

**Symptôme** : workflows n8n en mode "test" (exécution manuelle) accessibles publiquement via `/webhook-test/`.

**Cause** : si Caddy proxy-passe tout le trafic vers n8n sans filtrage de chemin, les webhooks de test sont accessibles publiquement.

**Solution** : dans la config Caddy, restreindre `/webhook-test/` aux IPs internes ou bloquer entièrement en production. Seul `/webhook/` (mode production) doit être exposé.
