#!/usr/bin/env bash
# Menerbitkan APK admin hasil build_admin_apk.sh ke backend, sehingga HP kasir
# menawarkan pembaruan. Dipakai workflow "Rilis Aplikasi Kasir".
#
# Env: REHAT_ADMIN_API_KEY (= ADMIN_API_KEY di Railway), RELEASE_NOTES, ANDROID_HOME
set -euo pipefail

API="${API_BASE_URL:-https://rehat-backend-production.up.railway.app/v1}/admin/app-releases"
META=build/app/outputs/apk/admin/release/output-metadata.json
: "${REHAT_ADMIN_API_KEY:?belum diisi}"

# Hanya arm64: HP kasir modern, dan printer label Niimbot hanya mendukung arm64.
ENTRY=$(jq -ce '.elements[] | select(any(.filters[]?; .value == "arm64-v8a"))' "$META")
CODE=$(jq -r .versionCode <<<"$ENTRY")
NAME=$(jq -r .versionName <<<"$ENTRY")
APK="$(dirname "$META")/$(jq -r .outputFile <<<"$ENTRY")"
SIZE=$(wc -c <"$APK" | tr -d ' ')

# APK berkunci debug akan ditolak Android di semua HP kasir. Jangan diterbitkan.
APKSIGNER=$(ls "$ANDROID_HOME"/build-tools/*/apksigner | sort -V | tail -1)
CERT=$("$APKSIGNER" verify --print-certs "$APK")
if ! grep -q "CN=Rehat Coffeehouse" <<<"$CERT"; then
  echo "❌ APK tidak ditandatangani kunci rilis Rehat. Dibatalkan." >&2
  exit 1
fi

# Kunci API lewat stdin, bukan argumen, agar tak terlihat di daftar proses.
api() {
  local out status
  out=$(printf 'x-admin-key: %s\n' "$REHAT_ADMIN_API_KEY" |
    curl -sS -w '\n%{http_code}' -H @- -H 'Content-Type: application/json' -d "$2" "$API$1")
  status=${out##*$'\n'}
  out=${out%$'\n'*}
  if [[ "$status" != 2* ]]; then
    echo "❌ Server menolak ($status): $out" >&2
    return 1
  fi
  echo "$out"
}

echo "Mengunggah versi $NAME ($CODE), $((SIZE / 1024 / 1024)) MB…"
RES=$(api /upload-url "{\"version_code\":$CODE}")
curl -sS --fail-with-body -o /dev/null -X PUT \
  -H 'Content-Type: application/vnd.android.package-archive' \
  --data-binary @"$APK" "$(jq -r .data.upload_url <<<"$RES")"

BODY=$(jq -n --argjson code "$CODE" --arg name "$NAME" --argjson size "$SIZE" --arg notes "${RELEASE_NOTES:-}" \
  '{version_code: $code, version_name: $name, size: $size, notes: $notes}')
api "" "$BODY" >/dev/null
echo "✅ Versi $NAME terbit. HP kasir akan menawarkan pembaruan."
