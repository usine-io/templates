# Caddy — reverse proxy interne (exemple projet ACME)

> Document générique. Substituer `acme` par le slug du site et `<domain>` par la zone Cloudflare réelle.
> Aucun secret ici. Le `Caddyfile` de référence est dans `deploy/config/caddy/` du kit : le site ne le modifie pas.

---

## 1. Rôle

Caddy est le **démultiplexeur** placé derrière le tunnel. Une seule cible pour cloudflared (`http://caddy:80` sur le réseau du compose), et Caddy aiguille selon l'en-tête `Host` :

```
Cloudflare Tunnel
      │
      ▼
   Caddy  ── Host = SPARK_N8N_HOST ──► n8n:5678
      │
      └──── Host = SPARK_APP_HOST ──► /<app>/  → fichiers statiques
                                      /webhook/… → n8n
      (tout autre Host → 404)
```

Pourquoi pas un vhost par conteneur dans le tunnel : un seul point d'entrée, routage par chemin possible (statique d'un côté, n8n de l'autre), et ajouter un service ne touche pas au tunnel.

---

## 2. Noms d'hôte

Deux hôtes, réglables dans le `.env` du serveur :

| Variable | Défaut |
|---|---|
| `SPARK_N8N_HOST` | `<prefix>-n8n.<domain>` |
| `SPARK_APP_HOST` | `<prefix>-app.<domain>` |

Le compose les calcule et les passe à Caddy. Sur un domaine dédié au site, on peut les nommer directement (`n8n.<domain>`, `outils.<domain>`). Il n'y a pas d'autre vhost par défaut.

---

## 3. Le vhost « app »

Sur `SPARK_APP_HOST` :
- `/<app>/` sert `infra/apps/<app>/` (fichiers statiques). L'ancienne forme `/apps/<app>/` est encore servie.
- `/webhook/`, `/form/`, `/rest/`, `/healthz` restent à n8n, même si un dossier d'app porte ce nom.
- Tout le reste va à n8n.

Pour publier un front : déposer les fichiers dans `apps/<nom>/` du dossier projet, puis `bin/spark app <nom>`. Aucun changement de Caddyfile ni de compose.

Un vhost supplémentaire propre au site va dans `config/caddy/sites.d/<nom>.caddy` (il importe les snippets `maintenance` et `securite`). Il faut aussi le nommer dans `SPARK_TUNNEL_EXTRA_HOSTS`, régénérer la config du tunnel et créer le CNAME (cf. [`cloudflared.md`](cloudflared.md)).

---

## 4. Les deux directives critiques

### `auto_https off`

Cloudflare termine déjà le TLS. Si Caddy cherchait des certificats, le défi ACME échouerait (Caddy n'est pas joignable depuis Internet) et les journaux se rempliraient d'erreurs. Donc : `auto_https off` et vhosts en `http://`.

### `header_up X-Forwarded-Proto https`

Caddy reçoit du HTTP, mais l'utilisateur voit du HTTPS. Sans cet en-tête, n8n génère des URLs en `http://`, refuse les cookies `Secure` (erreur « secure cookie ») et casse ses websockets. Le Caddyfile du kit le pose dans le snippet `proxy_n8n`.

---

## 5. Ce que le kit apporte déjà

- En-têtes de sécurité sur toutes les réponses, erreurs comprises.
- Journal d'accès JSON, avec rotation.
- Page de maintenance : `touch config/caddy/MAINTENANCE` puis reload donne un 503 partout. `rm` puis reload pour revenir.
- `404` explicite à tout `Host` inconnu.
- Port hôte lié à `127.0.0.1` uniquement : sondes locales, jamais le réseau.

Aucun secret côté Caddy. La protection vient de Cloudflare (Access, cf. [`cf-access.md`](cf-access.md)) et de l'authentification de n8n.

---

## 6. Cycle de vie

```bash
cd ~/infra
docker compose exec caddy caddy validate --config /etc/caddy/Caddyfile
docker compose exec caddy caddy reload --config /etc/caddy/Caddyfile   # sans coupure
docker compose logs caddy --tail 50
curl -sI http://127.0.0.1:18080/ -H "Host: acme-app.<domain>"          # depuis le serveur
```

Un avertissement `No files matching import glob pattern` est normal tant qu'aucun fichier n'existe dans `sites.d/`.

---

## 7. Piège connu : bind mount et `mv`

Si on déplace ou remplace un dossier monté en bind, Caddy continue de servir l'ancien inode. Après tout `mv` (ou `rm -rf` puis `mkdir`) sur un dossier monté : `docker compose restart caddy`. Voir [`pieges-n8n.md`](pieges-n8n.md), C1 et C2. `bin/spark app` remplace le dossier d'une app ; en cas de doute, vérifier que la page servie est la bonne.
