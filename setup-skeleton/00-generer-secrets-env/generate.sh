#!/usr/bin/env bash
# Génère les 6 secrets d'infrastructure pour infra/.env (alphabet URL-safe + JSON-safe).
# Usage :
#   ./generate.sh                         # imprime sur stdout
#   ./generate.sh >> ../../infra/.env     # ajoute à infra/.env (vérifier qu'elles n'y sont pas déjà !)
#
# Le kit fournit aussi deploy/scripts/init-env.sh, qui crée le .env entier : à préférer.

set -euo pipefail

gen() {
    LC_ALL=C tr -dc 'A-Za-z0-9-_' </dev/urandom | head -c 32
    echo
}

cat <<EOF
POSTGRES_ROOT_PASSWORD=$(gen)
N8N_DB_PASSWORD=$(gen)
SPARK_OWNER_PASSWORD=$(gen)
APP_RW_PASSWORD=$(gen)
APP_RO_PASSWORD=$(gen)
N8N_ENCRYPTION_KEY=$(gen)
EOF
