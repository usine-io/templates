# Référence de la stack d'un site Spark

> Contenu de référence sorti du `CLAUDE.md` (refonte du harnais) : utile à la demande, pas à chaque session.

## Services

| Service | Rôle | Port interne |
|---|---|---|
| n8n | Orchestration, workflows | 5678 |
| PostgreSQL 16 | Bases `n8n` et métier `spark` (rôles `spark_owner` : schéma ; `app_rw` : lecture-écriture sans DDL ; `app_ro` : lecture) | 5432 |
| Caddy | Reverse proxy, fichiers statiques | 80 (lié à `127.0.0.1` uniquement) |
| cloudflared | Tunnel Cloudflare (profil `tunnel` du compose) | aucun port entrant |

Caddy tourne avec `auto_https off` : Cloudflare gère le TLS. Caddy injecte `X-Forwarded-Proto https` pour que n8n se
croie en HTTPS.

Noms d'hôte : `SPARK_N8N_HOST` et `SPARK_APP_HOST` (défaut `<prefix>-n8n.<domain>` et `<prefix>-app.<domain>`).
Les apps statiques sont servies à `/<app>/` sur l'hôte app (l'ancienne forme `/apps/<app>/` l'est encore).

Il n'y a pas d'interface tableur pour les non-développeurs. Une piste future, optionnelle : Mathesar.

## Structure d'un dossier projet

Créé par `projet-site/init-projet.sh`. Il ne contient aucun secret.

```
<site>/
├── CLAUDE.md              instance du gabarit (valeurs du site)
├── LESSONS-LEARNED.md     notes opérationnelles
├── bin/spark              seul accès au serveur (n8n, sql, app, webhook, check, smoke)
├── .spark/site.env        mode d'accès, cible, chemin d'infra/ (sans secret)
├── workflows/             workflows n8n exportés
├── sql/                   migrations (rôle spark_owner)
├── apps/<nom>/            fronts statiques, publiés par `bin/spark app <nom>`
├── discovery/             fiches des logiciels étudiés
└── prd/                   un PRD par POC
```

Côté serveur, `infra/` contient `.env` (secrets, jamais copié), `compose.yml`, `config/` (Caddyfile, `sites.d/`,
init Postgres), `apps/` (fronts publiés) et `scripts/` (dont `n8n-api.sh`).

## Clé API n8n (après le premier accès à n8n)

Settings → n8n API → Create API Key → `N8N_API_KEY` dans le `.env` du serveur. `n8n-api.sh` la lit sans l'afficher.
Les credentials Postgres `spark-app-rw` et `spark-app-ro` se créent par `bin/spark n8n credential-postgres <nom> app_rw|app_ro`.

## Sizing Colima

4 GiB par défaut. Au-delà (stack lourde, LLM locaux en parallèle) : 6 GiB et plus, **seulement sur un Mac de 16 Go
ou plus**. Sur un Mac de 8 Go, la VM et les sessions d'agents se disputent la RAM : surveiller le débit de swap
(`vm_stat`, Swapins/Swapouts), pas seulement son volume. Diagnostic mémoire dans la VM : `docker run --rm alpine free -h`.

## n8n : lire des fichiers du repo

Le node « Read/Write Files from Disk » n'accepte par défaut que `/home/node/.n8n-files/`. Monter le dossier voulu
dessous, en lecture seule :

```yaml
# infra/compose.yml, service n8n
volumes:
  - n8n_data:/home/node/.n8n
  - ../discovery:/home/node/.n8n-files/discovery:ro
```

`N8N_RESTRICT_FILE_ACCESS_TO` existe mais n'est pas toujours respecté : préférer le montage.

## Tunnel Cloudflare

Le connecteur tourne dans le compose (profil `tunnel`). Sa configuration est générée depuis le `.env` par
`scripts/tunnel-config.sh`, jamais à la main. Détail : `docs/cloudflared.md`.
