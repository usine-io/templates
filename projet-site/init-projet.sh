#!/usr/bin/env bash
# projet-site/init-projet.sh — cree le dossier projet d'un site Spark (poste de l'operateur ou serveur).
#
# Usage : init-projet.sh --dossier <chemin> --nom <site> --acces lima|ssh|local --cible <vm|user@hote|->
#                        --n8n-host <hote> --app-host <hote> [--infra <chemin>] [--user <compte>]
#   --acces lima   : la stack tourne dans une VM Lima de ce poste (--cible = nom de la VM)
#   --acces ssh    : serveur distant joignable par cle (--cible = user@hote ou alias ~/.ssh/config)
#   --acces local  : Claude Code tourne sur le serveur lui-meme (--cible -)
#   --infra        : repertoire infra/ du site sur le serveur (defaut /opt/spark/infra, Linux)
#   --user         : compte qui porte la stack, pour --acces lima (defaut spark)
#   --port         : port local de Caddy sur le serveur (SPARK_HOST_HTTP_PORT, defaut 18080)
# Cree : CLAUDE.md (instance du gabarit, valeurs du site), bin/spark (seul acces au serveur),
# .spark/site.env (sans secret), .claude/settings.json, .gitignore, LESSONS-LEARNED.md, workflows/,
# sql/, apps/, discovery/, prd/, puis `git init`. Refuse un dossier qui contient deja un CLAUDE.md.
# Ne lit, ne copie ni n'ecrit aucun secret. Etape suivante : `bin/spark check`.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATES="$(cd "$HERE/.." && pwd)"
die() { printf 'ERREUR: %s\n' "$*" >&2; exit 2; }

dossier="" nom="" acces="" cible="" n8n="" app="" infra=/opt/spark/infra user=spark port=18080
while [ $# -gt 0 ]; do
  case "$1" in
    --dossier) dossier="${2:-}"; shift 2 ;;
    --nom) nom="${2:-}"; shift 2 ;;
    --acces) acces="${2:-}"; shift 2 ;;
    --cible) cible="${2:-}"; shift 2 ;;
    --n8n-host) n8n="${2:-}"; shift 2 ;;
    --app-host) app="${2:-}"; shift 2 ;;
    --infra) infra="${2:-}"; shift 2 ;;
    --user) user="${2:-}"; shift 2 ;;
    --port) port="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,/^[^#]/{/^#/p;}' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "option inconnue : $1" ;;
  esac
done
for v in dossier nom acces cible n8n app; do [ -n "${!v}" ] || die "--${v/n8n/n8n-host} manquant (voir --help)"; done
[ -n "$app" ] || die "--app-host manquant"
case "$acces" in lima|ssh|local) ;; *) die "--acces : lima, ssh ou local" ;; esac
case "$nom$n8n$app" in *[!A-Za-z0-9.-]*) die "--nom et les hotes : lettres, chiffres, . et - seulement" ;; esac
[ -e "$dossier/CLAUDE.md" ] && die "$dossier/CLAUDE.md existe deja : rien n'est modifie"

mkdir -p "$dossier"/{.spark,.claude,bin,workflows,sql,apps,discovery,prd}
dossier="$(cd "$dossier" && pwd)"
G="$HERE/gabarit"
cp "$G/bin/spark" "$dossier/bin/spark" && chmod 755 "$dossier/bin/spark"
cp "$G/.claude/settings.json" "$dossier/.claude/settings.json"
cp "$G/gitignore" "$dossier/.gitignore"
[ -f "$dossier/LESSONS-LEARNED.md" ] || cp "$G/LESSONS-LEARNED.md" "$dossier/LESSONS-LEARNED.md"
for d in workflows sql apps discovery prd; do [ -n "$(ls -A "$dossier/$d")" ] || : > "$dossier/$d/.keep"; done
{
  printf '# Acces au serveur du site (aucun secret). Lu par bin/spark.\n'
  printf 'SPARK_ACCES=%q\nSPARK_CIBLE=%q\nSPARK_INFRA=%q\nSPARK_USER=%q\n' "$acces" "$cible" "$infra" "$user"
  printf 'SPARK_N8N_HOST=%q\nSPARK_APP_HOST=%q\nSPARK_PORT=%q\n' "$n8n" "$app" "$port"
} > "$dossier/.spark/site.env"
sed -e "s|{{NOM}}|$nom|g" -e "s|{{N8N_HOST}}|$n8n|g" -e "s|{{APP_HOST}}|$app|g" -e "s|{{ACCES}}|$acces|g" \
    -e "s|{{CIBLE}}|$cible|g" -e "s|{{INFRA}}|$infra|g" -e "s|{{TEMPLATES}}|$TEMPLATES|g" \
    "$G/CLAUDE.md.tmpl" > "$dossier/CLAUDE.md"
[ -d "$dossier/.git" ] || git -C "$dossier" init -q
printf 'dossier projet cree : %s\nensuite : cd %q && bin/spark check\n' "$dossier" "$dossier"
