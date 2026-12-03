# Getting Started — premier boot d'un dossier projet Spark

> **Si tu es Claude Code et que l'utilisateur te dit « suis ce guide » :** execute les etapes dans l'ordre. Demande confirmation avant chaque action qui modifie le systeme (copie de skills, creation de credentials). Arrete-toi apres `bin/spark check` pour rapporter.
>
> **Si tu es humain :** suis-le a la main, ou dis a Claude *« lis GETTING-STARTED.md et execute-le »*.

**Scope** : preparer le **dossier projet** d'un site, sur un poste ou la stack Spark tourne deja (ou est joignable).

**Pre-requis** : la stack est installee (Postgres, n8n, Caddy, tunnel). Sinon, voir [spark-kit](https://github.com/spark-kit/spark-kit) (installation).

Temps cible : 15 minutes.

---

## 1. Verifier le poste

| Outil | Verification | Si absent |
|---|---|---|
| Claude Code | `claude --version` | https://claude.com/claude-code |
| git | `git --version` | present par defaut sur macOS |
| jq | `jq --version` | `brew install jq` (requis par `bin/spark`) |
| Acces au serveur | selon le mode : VM Lima, SSH par cle, ou Claude Code sur le serveur | voir `projet-site/init-projet.sh --help` |

Facultatif : `tmux` pour garder une session Claude ouverte apres une coupure SSH.

---

## 2. Installer les skills (une fois par poste)

Les skills sont dans ce depot. Elles vont dans `~/.claude/skills/`, valables pour toutes les sessions.

```bash
cp -R skills/spark-* ~/.claude/skills/
ls ~/.claude/skills/ | grep ^spark-
```

Dans Claude Code, `/skill spark-stack-ops` doit afficher la skill. Sinon, refaire la copie.

---

## 3. Creer le dossier projet

```bash
projet-site/init-projet.sh --dossier ~/projects/acme --nom acme \
  --acces ssh --cible spark@serveur.acme.example \
  --n8n-host acme-n8n.acme.example --app-host acme-app.acme.example
```

`--acces` vaut `lima` (VM sur ce poste), `ssh` (serveur distant) ou `local` (Claude Code sur le serveur). `--help` liste les options.

Le script cree `CLAUDE.md` (briefing agent du site), `bin/spark` (seul acces au serveur), `.spark/site.env` (sans secret), `workflows/`, `sql/`, `apps/`, `discovery/`, `prd/`, puis `git init`. Il ne lit ni n'ecrit aucun secret.

Les noms d'hote sont ceux de `SPARK_N8N_HOST` et `SPARK_APP_HOST` cote serveur. Par defaut `<prefix>-n8n.<domain>` et `<prefix>-app.<domain>`, mais on peut les regler.

**Jamais commiter un `.env`.** Les secrets restent sur le serveur.

---

## 4. Creer les credentials n8n si absentes

Deux credentials Postgres donnent a n8n l'acces a la base metier `spark` : `spark-app-rw` (lecture-ecriture) et `spark-app-ro` (lecture). Les mots de passe sont lus sur le serveur, jamais affiches.

```bash
cd ~/projects/acme
bin/spark n8n credential-postgres spark-app-rw app_rw
bin/spark n8n credential-postgres spark-app-ro app_ro
```

Rejouer la commande ne cree pas de doublon. Les credentials des logiciels metier (cles API, OAuth) se saisissent a la main dans l'interface n8n, jamais dans un fichier.

---

## 5. Controler l'outillage

```bash
bin/spark status    # etat des conteneurs
bin/spark check     # API n8n, credentials Postgres, SQL, apps
```

Chaque ligne doit etre `OK`. Un `FAIL` dit quelle commande relancer.

---

## 6. Test de bout en bout

```bash
bin/spark smoke
```

Le test cree un workflow temporaire : appel du webhook, n8n, ecriture dans Postgres avec `spark-app-rw`, relecture avec `app_ro`. Puis il supprime le workflow et la table. S'il passe, la chaine est saine.

---

## 7. Et ensuite

1. **[crash-test/](crash-test/)** — premier prototype guide (mini-CRM).
2. **[BIENVENUE.md](BIENVENUE.md)** — guide du builder au quotidien.
3. **[CLAUDE.md](CLAUDE.md)** — le briefing agent, deja instancie dans ton dossier par `init-projet.sh`.

En cas de probleme : [docs/pieges-n8n.md](docs/pieges-n8n.md), puis `INCIDENTS.md` du kit, puis `LESSONS-LEARNED.md` du dossier projet.
