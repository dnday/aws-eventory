#!/usr/bin/env bash
# Uji persistensi, keamanan tambahan, dan skenario kegagalan/pemulihan (failure/recovery).
#   [1] Persistensi: data acara tetap ada setelah Lambda di-cold-start ulang (konfigurasi diubah).
#   [2] Keamanan   : token dipalsukan, akses langsung ke bucket data, edit acara milik orang lain.
#   [3] Kegagalan  : event-service dimatikan (reserved concurrency 0), API gagal, lalu dipulihkan
#                    dan data yang dibuat sebelum gangguan masih utuh.
#   [4] Monitoring : error Lambda memicu alarm CloudWatch (ALARM -> email SNS). Lewati dengan SKIP_ALARM=1.
# Output disimpan ke docs/evidence/failure-recovery-output.txt.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$ROOT/.stack-outputs.env" ] || { echo "Jalankan scripts/deploy.sh dulu."; exit 1; }
# shellcheck disable=SC1091
source "$ROOT/.stack-outputs.env"
export AWS_DEFAULT_REGION="$REGION"
OUT="$ROOT/docs/evidence/failure-recovery-output.txt"
FN=eventory-event-service
PASS=0; FAIL=0

check() {  # check <nama> <status-diharapkan> <status-didapat>
  if [ "$2" = "$3" ]; then echo "  OK    $1 -> $3"; PASS=$((PASS+1));
  else echo "  GAGAL $1 -> dapat $3, harusnya $2"; FAIL=$((FAIL+1)); fi
}
call() {  # call <method> <url> <token|-> [body]  -> isi $CODE dan $BODY
  local args=(-s -w '\n%{http_code}' -X "$1" "$2")
  [ "$3" != "-" ] && args+=(-H "Authorization: Bearer $3")
  [ -n "${4:-}" ] && args+=(-H 'content-type: application/json' -d "$4")
  local res; res=$(curl "${args[@]}")
  CODE=$(tail -n1 <<<"$res"); BODY=$(sed '$d' <<<"$res")
  echo "> $1 ${2#https://*/} ${4:-}"; echo "< $CODE $(cut -c1-160 <<<"$BODY")"
}
json() { python3 -c 'import sys,json; print(json.loads(sys.argv[1])[sys.argv[2]])' "$BODY" "$1" 2>/dev/null; }
wait_fn() { aws lambda wait function-updated --function-name "$FN"; }

PW="uji$(date +%s)a1"
token_for() {
  local cred="{\"email\":\"$1\",\"password\":\"$PW\"}"
  curl -s -o /dev/null -X POST "$AUTH_URL/auth/register" -H 'content-type: application/json' -d "$cred"
  "$ROOT/scripts/add_organizer.sh" "$1" >/dev/null
  curl -s -X POST "$AUTH_URL/auth/login" -H 'content-type: application/json' -d "$cred" \
    | python3 -c 'import sys,json; print(json.load(sys.stdin).get("token",""))'
}
USER_O="fail-org@eventory.test"; USER_O2="fail-org2@eventory.test"
TOKEN_O=$(token_for "$USER_O"); TOKEN_O2=$(token_for "$USER_O2")
NEW='{"title":"Uji Persistensi Eventory","category":"WORKSHOP","venue":"Lab Komputer","startAt":"2026-12-20T10:00","price":0,"quota":40}'

{
echo "Uji failure/recovery Eventory  |  $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo

echo "[1] Persistensi data"
call POST "$EVENTS_URL/events" "$TOKEN_O" "$NEW"; check "Buat acara" 201 "$CODE"
ID=$(json eventId)
echo "Paksa cold start: ubah konfigurasi $FN supaya semua execution environment lama dibuang"
OLD_DESC=$(aws lambda get-function-configuration --function-name "$FN" --query Description --output text)
aws lambda update-function-configuration --function-name "$FN" --description "uji cold start $(date +%s)" >/dev/null && wait_fn
call GET "$EVENTS_URL/events/$ID" "$TOKEN_O"
check "Acara masih bisa dibaca setelah cold start" 200 "$CODE"
check "Judul acara sama persis" "Uji Persistensi Eventory" "$(json title)"
echo "Objek di S3: $(aws s3 ls "s3://$DATA_BUCKET/events/$ID.json")"

echo; echo "[2] Keamanan"
BAD="${TOKEN_O%?}"; [ "${TOKEN_O: -1}" = 0 ] && BAD+=1 || BAD+=0
call PUT "$EVENTS_URL/events/$ID" "$BAD" '{"title":"Diretas"}'
check "Token yang diubah 1 karakter ditolak" 401 "$CODE"
call PUT "$EVENTS_URL/events/$ID" "$TOKEN_O2" '{"title":"Diretas"}'
check "Penyelenggara lain tidak bisa mengubah acara" 403 "$CODE"
C=$(curl -s -o /dev/null -w '%{http_code}' "https://$DATA_BUCKET.s3.amazonaws.com/users/$USER_O.json")
check "Data akun tidak bisa dibaca langsung dari S3" 403 "$C"

echo; echo "[3] Kegagalan dan pemulihan event-service"
echo "Simulasi gangguan: reserved concurrency $FN = 0 (Lambda menolak semua request)"
aws lambda put-function-concurrency --function-name "$FN" --reserved-concurrent-executions 0 >/dev/null
sleep 5
call GET "$EVENTS_URL/events" -
if [ "$CODE" != 200 ]; then check "API gagal selama gangguan (bukan 200)" "$CODE" "$CODE"; else check "API gagal selama gangguan" "bukan 200" 200; fi
C=$(curl -s -o /dev/null -w '%{http_code}' "$WEBSITE_URL/")
check "Website statis tetap bisa dibuka (CloudFront + S3)" 200 "$C"
echo "Pemulihan: hapus batas concurrency"
aws lambda delete-function-concurrency --function-name "$FN"
sleep 5
call GET "$EVENTS_URL/events" -;            check "API pulih" 200 "$CODE"
call GET "$EVENTS_URL/events/$ID" "$TOKEN_O"; check "Acara dari sebelum gangguan masih utuh" 200 "$CODE"

if [ "${SKIP_ALARM:-0}" != 1 ]; then
  echo; echo "[4] Monitoring: error Lambda memicu alarm"
  aws lambda invoke --function-name "$FN" --payload '{}' --cli-binary-format raw-in-base64-out /tmp/fail.json >/dev/null
  echo "Invoke dengan event rusak: $(head -c 120 /tmp/fail.json)"
  STATE=""
  for _ in $(seq 1 24); do  # tunggu sampai 8 menit (periode alarm 5 menit)
    STATE=$(aws cloudwatch describe-alarms --alarm-names "$FN-errors" --query 'MetricAlarms[0].StateValue' --output text)
    [ "$STATE" = ALARM ] && break; sleep 20
  done
  check "Alarm $FN-errors berubah ke ALARM (email SNS terkirim)" ALARM "$STATE"
fi

echo; echo "Bersih-bersih"
aws lambda update-function-configuration --function-name "$FN" --description "${OLD_DESC/None/}" >/dev/null && wait_fn
call DELETE "$EVENTS_URL/events/$ID" "$TOKEN_O"; check "Hapus acara uji" 204 "$CODE"

echo; echo "Hasil: $PASS lulus, $FAIL gagal"
} | tee "$OUT"

aws lambda delete-function-concurrency --function-name "$FN" 2>/dev/null  # jaga-jaga kalau script terhenti di tengah
for u in "$USER_O" "$USER_O2"; do aws s3 rm "s3://$DATA_BUCKET/users/$u.json" >/dev/null 2>&1; done
echo "Output tersimpan di docs/evidence/failure-recovery-output.txt"
