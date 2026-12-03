# Cloudflare Tunnel — exemple projet ACME

> Document générique. Substituer `acme` par le slug du site et `<domain>` par la zone Cloudflare réelle.
> Aucun secret ici. Pour **authentifier** les hôtes exposés par le tunnel, voir [`cf-access.md`](cf-access.md).

---

## 1. Le modèle

Le tunnel est **local-managed** : la configuration (ingress) est un fichier YAML sur le serveur, généré depuis le `.env`. Pas de dashboard à cliquer, tout se versionne.

Le connecteur `cloudflared` tourne **dans le compose** (service `cloudflared`, profil `tunnel`), sur le réseau interne de la stack. Il vise `http://caddy:80`. Image figée par tag et digest. Il redémarre avec le reste de la stack.

Une variante existe : cloudflared sur l'hôte (binaire + service système), avec `tunnel-config.sh --host`. Jamais les deux à la fois : un seul connecteur par tunnel.

```
Navigateur
   │  https://acme-app.<domain>/...
   ▼
Cloudflare  ← CNAME vers <tunnel-id>.cfargotunnel.com
   │  tunnel chiffré (sortant)
   ▼
cloudflared (conteneur)
   │  ingress : chaque hôte → http://caddy:80
   ▼
Caddy → n8n ou fichiers statiques
```

Rien n'est ouvert en entrée sur le serveur. Seul cloudflared parle vers l'extérieur (sortant, 443 et 7844).

---

## 2. Hôtes exposés

Deux hôtes par défaut, tous deux vers le même tunnel :
- `SPARK_APP_HOST` (défaut `acme-app.<domain>`) : apps statiques et webhooks
- `SPARK_N8N_HOST` (défaut `acme-n8n.<domain>`) : éditeur n8n

Un hôte supplémentaire (vhost dans `sites.d/`) s'ajoute par `SPARK_TUNNEL_EXTRA_HOSTS` dans le `.env`.

---

## 3. Variables du `.env`

| Variable | Rôle |
|---|---|
| `SPARK_PREFIX`, `SPARK_DOMAIN` | Forment les noms d'hôte par défaut |
| `SPARK_N8N_HOST`, `SPARK_APP_HOST` | Noms d'hôte explicites (facultatifs) |
| `SPARK_TUNNEL_ID` | UUID du tunnel (créé une fois) |
| `SPARK_TUNNEL_DIR` | Dossier du certificat et du `<UUID>.json`, monté en lecture seule dans le conteneur |
| `SPARK_TUNNEL_EXTRA_HOSTS` | Hôtes supplémentaires pour l'ingress |
| `COMPOSE_PROFILES` | `tunnel` pour démarrer le connecteur |

Le `<UUID>.json` (identifiants du tunnel) est un secret : il reste sur le serveur, jamais dans Git.

---

## 4. Mise en place (une fois par site)

```bash
cloudflared login                                  # lie le compte Cloudflare
cloudflared tunnel create spark-acme               # donne l'UUID, écrit <UUID>.json
# renseigner SPARK_TUNNEL_ID et SPARK_TUNNEL_DIR dans le .env
~/infra/scripts/tunnel-config.sh                   # écrit config.yml depuis le .env
cd ~/infra && docker compose --profile tunnel run --rm --no-deps cloudflared \
  tunnel --config /etc/cloudflared/config.yml ingress validate     # attendu : OK
# puis COMPOSE_PROFILES=tunnel dans le .env, et docker compose up -d
cloudflared tunnel route dns spark-acme acme-n8n.<domain>
cloudflared tunnel route dns spark-acme acme-app.<domain>
```

Le profil est activé **après** la génération du `config.yml` : sinon le conteneur redémarre en boucle faute de fichier. `tunnel-config.sh --check` dit si le fichier est à jour par rapport au `.env`.

Vérification :

```bash
docker compose ps cloudflared        # Up, pas Restarting
curl -sI https://acme-app.<domain>/  # réponse de Caddy ou de Cloudflare Access
```

---

## 5. Un seul connecteur

Le paquet du système peut avoir installé son propre service `cloudflared`. Deux connecteurs sur deux configurations se disputent le tunnel. Vérifier qu'aucun service hôte ne tourne si le conteneur est utilisé, et inversement.

Pour retirer le conteneur : `docker compose --profile tunnel stop cloudflared && docker compose --profile tunnel rm -f cloudflared`, puis vider `COMPOSE_PROFILES`. Vider seulement le profil ne le retire pas.

---

## 6. Pourquoi c'est sûr

- Aucun port ouvert en entrée, Caddy lié à `127.0.0.1`.
- TLS terminé par Cloudflare, renouvelé sans intervention.
- Aucun secret dans le fichier d'ingress.
- `.env` et `<UUID>.json` jamais commités.

---

## 7. Nouveau site sur la même machine

Un nouveau préfixe, son propre tunnel et son propre `.env`. Les sites ne partagent ni fichier de configuration ni connecteur.
