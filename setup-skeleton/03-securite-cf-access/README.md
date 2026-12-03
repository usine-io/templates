# Step 03 — Sécurité / authentification (Cloudflare Access) — OPTIONNEL

> 🔒 Brique de **durcissement**. Ferme l'accès anonyme aux vhosts exposés : identité posée au bord Cloudflare (CF Access) devant l'hôte n8n et l'hôte app, + headers de sécurité Caddy (déjà posés par le kit).
> ⏱️ **~60–90 min** (dashboard, 2 hôtes, première fois). Réversible à 100 %.
> 👤 Acteur : **humain** (clics Cloudflare + édition Caddyfile) ; **Claude** pour la vérification/audit.

## Pourquoi (et pourquoi c'est optionnel mais recommandé)

La stack cœur (steps 00→01) tourne **sans** cette brique. Mais dès que le tunnel est actif, les 2 hôtes sont sur Internet : page de login n8n publique, écrans métier et `/webhook/api/*` joignables par un anonyme qui devine l'URL (certificate transparency, scan DNS). Optionnel techniquement, **obligatoire de fait avant d'y mettre de la donnée réelle**.

Modèle de menace + standard de durcissement complet : **`SECURITY.md`** (repo méta `spark-kit`).
Runbook pas-à-pas CF Access (dashboard + Terraform + Service Tokens + vérif) : **[`docs/cf-access.md`](../../docs/cf-access.md)**.

## Ce que la brique couvre (2 sous-briques)

| Sous-brique | Effet | Référence |
|---|---|---|
| **CF Access** devant l'hôte n8n et l'hôte app | un anonyme reçoit un `302` vers un mur de login (SSO/OTP) au lieu de l'app | `cf-access.md` §3 + §10 |
| **Headers Caddy** (HSTS, X-Frame, X-Content-Type, Referrer-Policy, Permissions-Policy, `-X-Powered-By`) | durcit chaque réponse | `SECURITY.md` §2.2 |

## Phase 1 — Prérequis humains (~10–15 min)

- [ ] Tunnel actif : les 2 hôtes répondent en HTTPS (étape 4 du README méta).
- [ ] Compte **Cloudflare Zero Trust activé** (gratuit jusqu'à 50 users). Noter le **team domain** (`<slug>.cloudflareaccess.com`, sous *Settings → Custom Pages*).
- [ ] Choisir la méthode d'identité : **Microsoft Entra ID** (si M365), sinon **Google OAuth**, sinon **One-time PIN** (code email, zéro config — parfait pour démarrer/tester).

## Options Cloudflare à prendre (récap décisionnel)

| Option | Où dans Cloudflare | Pourquoi / quand |
|---|---|---|
| Activer **Zero Trust** | dash → Zero Trust | prérequis de tout le reste |
| Brancher un **IdP** ou laisser **One-time PIN** | Zero Trust → Settings → Authentication | méthode de login des humains |
| **1 Access Application** (Self-hosted) **par vhost** | Zero Trust → Access → Applications | c'est ce qui ferme l'accès anonyme |
| **Policy Allow** (emails, ou *emails ending in* `@client.tld`) | dans chaque application | qui a le droit d'entrer |
| **Service Token** | Zero Trust → Access → Service Auth | laisser passer une **machine** (script hôte, sonde, callback SaaS) — rotation **90 j** |
| Token API scope **`Access: Apps and Policies — Edit`** | dash → My Profile → API Tokens | seulement si on fait la voie **Terraform** (IaC multi-sites). ⚠️ le token `Zone:DNS:Edit` du tunnel ne suffit pas |
| (Recommandé) **WAF + Rate Limiting** sur la zone | dash → Security | ralentir le bruteforce des pages de login restantes |

> 💡 Un worker ou un script interne qui tape un vhost **depuis le réseau Docker interne** (`http://service:port`) n'est **pas** concerné par Access — il ne traverse jamais Cloudflare. Seuls les appelants qui passent par le bord CF ont besoin d'un Service Token.

## Phase 2 — Exécution (~30–45 min)

Ordre éprouvé (détail : `cf-access.md` §10) — protéger les hôtes un par un sans rien casser :

1. **L'hôte n8n d'abord** (cobaye, faible trafic) : Access → Applications → Add → Self-hosted → domain = `SPARK_N8N_HOST` (défaut `<prefix>-n8n.<domain>`) → policy Allow (tes emails) → IdP/OTP → session 24h → Save. Vérifier qu'un anonyme prend un `302` et que l'outillage agent interne reste vert.
2. **L'hôte app** : ⚠️ **pré-requis code, pas Cloudflare** — les fronts doivent appeler leur API en **same-origin** (`/webhook/...`), jamais l'URL absolue d'un autre sous-domaine, et **aucune iframe** d'un autre sous-domaine (sinon les XHR cassent sous Access). Puis créer l'app Access. **Coupe l'accès anonyme immédiatement** → fenêtre dédiée + prévenir l'équipe.
3. **Outillage hôte** : `bin/spark` et `n8n-api.sh` passent par le Caddy local du serveur (`http://127.0.0.1:<port>` + en-tête `Host`) : ils restent insensibles à Access, sans Service Token.
4. **Headers Caddy** : déjà posés par le Caddyfile du kit (`SECURITY.md` §2.2). Vérifier seulement qu'aucun vhost ajouté dans `sites.d/` n'oublie d'importer le snippet `securite`.

## Phase 3 — Validation (~10 min)

```bash
PREFIX=<prefix>; DOMAIN=<domain>
# Auth devant chaque hôte — attendu : 302/403 -> *.cloudflareaccess.com
for h in $PREFIX-n8n $PREFIX-app; do   # ou les valeurs de SPARK_N8N_HOST / SPARK_APP_HOST
  curl -sS -o /dev/null -w "$h : %{http_code} -> %{redirect_url}\n" --max-time 10 "https://$h.$DOMAIN/"
done
# Headers de sécurité présents (cf. SECURITY.md §6.1)
```

- Anonyme → `302/403` vers le team domain sur les 2 hôtes.
- Parcours **humain authentifié** en navigateur : login CF → l'app charge → une action réelle → les XHR `/webhook/*` passent (cookie same-origin).
- **Outillage interne intact** : n8n→Postgres (réseau interne) répond toujours ; `bin/spark check` reste vert.

Audit complet (headers, webhooks publics, API 401, findings types `FX-01…11`) : `SECURITY.md` §6–§7.

## Phase 4 — Teardown / rollback

- Supprimer les **Access Applications** (dashboard) → retour immédiat au `200`. Aucun impact sur le tunnel ni le DNS.
- Retirer le bloc `header` du Caddyfile + `restart caddy` si on veut aussi annuler le durcissement HTTP.
- Révoquer les Service Tokens créés.

## Sources

- Runbook CF Access (dashboard + Terraform + Service Tokens) : [`docs/cf-access.md`](../../docs/cf-access.md)
- Standard de durcissement (modèle de menace, headers, CORS, audit, findings) : `SECURITY.md` (repo méta `spark-kit`)
- Recettes Caddy par site : `infra/docs/caddy.md` (repo du site)
- PRD type « Auth Entra ID / M365 via CF Access » : voir le PRD d'authentification d'un site déjà déployé
