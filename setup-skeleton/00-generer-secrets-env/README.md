# Step 00 — Générer les secrets `.env`

> Génère les secrets de la stack (6 entrées) avec un alphabet **URL-safe ET JSON-safe** (`A-Za-z0-9-_`, 32 caractères).
> **Pourquoi cet alphabet** : les secrets `openssl rand -base64` peuvent contenir `&`, `=`, `+`, `/`, `%` qui cassent les confs URL-based (un mot de passe à caractères spéciaux a déjà fait boucler un service). Cet alphabet survit à : URL, query string, JSON inline, shell, ligne de commande.

## Quand l'utiliser

À l'**installation initiale** d'un nouveau site Spark, **avant** le premier `docker compose up`.

Pour un site déjà déployé, c'est terminé — ne pas relancer (ça ne touche pas le `.env` existant, mais ne sert à rien).

## Procédure

```bash
cd setup/00-generer-secrets-env
./generate.sh
```

Le script imprime 6 lignes `KEY=valeur` sur stdout. À toi de les rediriger vers `.env` :

```bash
./generate.sh >> ../../infra/.env
```

⚠️ **Ne JAMAIS** lancer ça sur une `.env` existante peuplée — ça doublerait les clés (Docker prendrait la dernière mais c'est désordre). Vérifier `cat ../../infra/.env` avant.

## Variables générées

- `POSTGRES_ROOT_PASSWORD`
- `N8N_DB_PASSWORD`
- `SPARK_OWNER_PASSWORD` (rôle `spark_owner`, schéma)
- `APP_RW_PASSWORD` (rôle `app_rw`)
- `APP_RO_PASSWORD` (rôle `app_ro`)
- `N8N_ENCRYPTION_KEY`

## Variables **non** générées (à compléter à la main)

Voir `infra/.env.example` :
- `SPARK_DOMAIN`, `SPARK_PREFIX`, `SPARK_TUNNEL_ID`, `SPARK_TUNNEL_DIR`, `SPARK_HOST_HTTP_PORT` — config par-site
- `SPARK_N8N_HOST`, `SPARK_APP_HOST` — facultatifs, noms d'hôte explicites
- `N8N_API_KEY` — créée dans n8n (step 01)

> Le kit livre `deploy/scripts/init-env.sh`, qui crée le `.env` complet (secrets compris, droits `600`). Ce step reste utile pour régénérer des secrets isolés.

## Validation

```bash
./generate.sh | grep -Ec '^[A-Z0-9_]+=[A-Za-z0-9_-]{32}$'
# attendu : 6
```

Compatible BSD grep (macOS) — utilise `-E` (ERE) pour `+` et `{32}` sans backslashes. La classe `[A-Z0-9_]` côté clé est nécessaire parce que certaines vars contiennent des chiffres (ex: `N8N_DB_PASSWORD`).
