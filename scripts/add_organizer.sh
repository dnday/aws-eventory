#!/usr/bin/env bash
# Jadikan akun yang sudah terdaftar sebagai penyelenggara (grup Cognito "penyelenggara").
# Contoh: ./scripts/add_organizer.sh hmti@contoh.ac.id
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/.stack-outputs.env"
export AWS_DEFAULT_REGION="$REGION"
EMAIL=$(tr '[:upper:]' '[:lower:]' <<<"${1:?pakai: ./scripts/add_organizer.sh email}")

aws cognito-idp admin-add-user-to-group --user-pool-id "$USER_POOL_ID" --username "$EMAIL" \
  --group-name penyelenggara 2>/dev/null || { echo "Akun $EMAIL belum terdaftar. Daftar dulu lewat website."; exit 1; }
echo "$EMAIL sekarang penyelenggara. Minta dia logout lalu login lagi supaya tokennya diperbarui."
