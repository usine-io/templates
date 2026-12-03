# Step 01 — Compte n8n, clé API, credentials Postgres

> Une fois la stack démarrée : créer le compte propriétaire de n8n (1× par site, à la première visite), générer la clé d'API qui permettra à `bin/spark` et à Claude de piloter n8n, puis créer les deux credentials Postgres.

## Pourquoi cette étape

- **Compte** : n8n demande un compte `owner` à la première visite. Sans lui, l'éditeur est inutilisable. Il faut un humain pour choisir le mot de passe.
- **Clé API** : elle ne peut pas être générée par script, il faut passer par l'interface. C'est le moment humain incompressible.
- **Credentials Postgres** : ils donnent aux workflows l'accès à la base `spark`. Ils se créent par script, sans afficher de mot de passe.

## Prérequis

- [ ] Step 00 fait (`infra/.env` peuplé)
- [ ] Stack démarrée : `cd infra && docker compose up -d`
- [ ] Services `healthy` : `docker compose ps`
- [ ] L'hôte n8n est accessible dans ton navigateur (`SPARK_N8N_HOST`, défaut `${SPARK_PREFIX}-n8n.${SPARK_DOMAIN}`)
- [ ] Un gestionnaire de mots de passe ouvert pour stocker le mot de passe créé

## Procédure

### 1.1 Compte owner n8n

1. Ouvrir l'hôte n8n dans le navigateur.
2. Première visite : formulaire **Set up owner account** (email, nom, mot de passe fort).
3. Enregistrer le mot de passe dans le gestionnaire avec le label `${SPARK_PREFIX} n8n owner`.

### 1.2 Clé API n8n

1. Dans n8n : avatar (en bas à gauche) → **Settings** → **n8n API** → **Create an API Key**.
2. Label : `setup-claude`. Pas d'expiration courte.
3. Copier la clé affichée. ⚠️ n8n ne la remontrera jamais : si tu fermes la modale sans copier, il faut en recréer une.
4. Dans ton terminal, sur le serveur, coller la commande, puis la clé quand demandé :

   ```bash
   read -rs -p "Colle la clé API n8n (puis entrée) : " key && \
     echo "N8N_API_KEY=$key" >> infra/.env && \
     echo "✓ N8N_API_KEY ajouté à infra/.env" && unset key
   ```

### 1.3 Credentials Postgres

Depuis le dossier projet (ou directement sur le serveur avec `infra/scripts/n8n-api.sh`) :

```bash
bin/spark n8n credential-postgres spark-app-rw app_rw
bin/spark n8n credential-postgres spark-app-ro app_ro
```

Rejouer la commande ne crée pas de doublon.

## Validation

```bash
bin/spark check
```

Attendu : API n8n `OK`, credentials `spark-app-rw` et `spark-app-ro` `OK`. Ensuite `bin/spark smoke`, le test de bout en bout (voir le README de `setup-skeleton`).

## ⚠️ `.env` n'est pas le coffre de credentials n8n

| Couche | Quoi | Où | À quoi ça sert |
|---|---|---|---|
| `infra/.env` | `N8N_API_KEY`, mots de passe de la stack | fichier du serveur, gitignored | Les **scripts** (`bin/spark`, `n8n-api.sh`) pour piloter n8n depuis l'extérieur |
| Credentials n8n | objets chiffrés par `N8N_ENCRYPTION_KEY` | base n8n | Les **nœuds des workflows** pour s'authentifier auprès de Postgres et des logiciels métier |

Règle simple : un secret de logiciel tiers (clé API, mot de passe SMTP) ne va **jamais** dans `infra/.env` ni dans le dépôt. Il se saisit directement dans n8n (Settings → Credentials).

---

## Anti-patterns / pièges

- **Clés dans le presse-papier** : le système garde la dernière valeur. Copier autre chose après usage.
- **Clés dans des messages** : ne jamais coller une clé dans un commit, un chat, un message à Claude. Si une clé a été exposée : la révoquer dans n8n, en créer une autre, refaire le step.
- **Réutiliser une clé entre sites** : non. Chaque site a ses propres clés. Nommer chaque clé (`setup-claude`, `cron-backup`…) pour les révoquer ciblement.

## Statut du step

- [ ] Compte n8n créé
- [ ] `N8N_API_KEY` ajouté à `infra/.env`
- [ ] Credentials `spark-app-rw` et `spark-app-ro` créés
- [ ] `bin/spark check` sans `FAIL`
