#!/usr/bin/env bash
# Uji persistensi, keamanan tambahan, dan skenario kegagalan/pemulihan (failure/recovery).
#   [1] Persistensi: acara di DynamoDB tetap utuh setelah semua execution environment Lambda dibuang (cold start).
#   [2] Keamanan   : token diubah 1 karakter, penyelenggara lain, CORS dari domain asing.
#   [3] Kegagalan  : event-service dimatikan (reserved concurrency 0), API gagal tetapi website tetap jalan,
#                    lalu dipulihkan dan data yang dibuat sebelum gangguan masih utuh.
#   [4] Monitoring : error Lambda memicu alarm CloudWatch (ALARM -> email SNS). Lewati dengan SKIP_ALARM=1.
# Output disimpan ke docs/evidence/failure-recovery-output.txt.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$ROOT/.stack-outputs.env" ] || { echo "Jalankan scripts/deploy.sh dulu."; exit 1; }
# shellcheck disable=SC1091
source "$ROOT/.stack-outputs.env"
export AWS_DEFAULT_REGION="$REGION"
OUT="$ROOT/docs/evidence/failure-recovery-output.txt"
COGNITO="https://cognito-idp.$REGION.amazonaws.com/"
FN=eventory-event-service
PASS=0; FAIL=0

check() {  # check <nama> <status-diharapkan> <status-didapat>
  if [ "$2" = "$3" ]; then echo "  OK    $1 -> $3"; PASS=$((PASS+1));
  else echo "  GAGAL $1 -> dapat $3, harusnya $2"; FAIL=$((FAIL+1)); fi
}
call() {  # call <method> <path> <token|-> [body]  -> isi $CODE dan $BODY
  local args=(-s -w '\n%{http_code}' -X "$1" "$API_URL$2")
  [ "$3" != "-" ] && args+=(-H "Authorization: Bearer $3")
  [ -n "${4:-}" ] && args+=(-H 'content-type: application/json' -d "$4")
  local res
  for _ in 1 2 3; do  # ulangi jika koneksi dari klien putus (kode 000), bukan jika API membalas error
    res=$(curl --max-time 20 "${args[@]}"); [ "$(tail -n1 <<<"$res")" != 000 ] && break; sleep 3
  done
  CODE=$(tail -n1 <<<"$res"); BODY=$(sed '$d' <<<"$res")
  echo "> $1 $2 ${4:-}"; echo "< $CODE $(cut -c1-160 <<<"$BODY")"
}
json() { python3 -c 'import sys,json; print(json.loads(sys.argv[1])[sys.argv[2]])' "$BODY" "$1" 2>/dev/null; }
wait_fn() { aws lambda wait function-updated --function-name "$FN"; }
cognito() {
  curl -s -X POST "$COGNITO" -H 'content-type: application/x-amz-json-1.1' \
    -H "x-amz-target: AWSCognitoIdentityProviderService.$1" -d "$2"
}
organizer_token() {  # daftar, jadikan penyelenggara, lalu login -> ID token
  cognito SignUp "{\"ClientId\":\"$CLIENT_ID\",\"Username\":\"$1\",\"Password\":\"$PW\",\"UserAttributes\":[{\"Name\":\"email\",\"Value\":\"$1\"}]}" >/dev/null
  "$ROOT/scripts/add_organizer.sh" "$1" >/dev/null
  cognito InitiateAuth "{\"ClientId\":\"$CLIENT_ID\",\"AuthFlow\":\"USER_PASSWORD_AUTH\",\"AuthParameters\":{\"USERNAME\":\"$1\",\"PASSWORD\":\"$PW\"}}" \
    | python3 -c 'import sys,json; print(json.load(sys.stdin).get("AuthenticationResult",{}).get("IdToken",""))'
}

PW="uji$(date +%s)a1"
USER_O="fail-org@eventory.test"; USER_O2="fail-org2@eventory.test"
TOKEN_O=$(organizer_token "$USER_O"); TOKEN_O2=$(organizer_token "$USER_O2")
NEW='{"title":"Uji Persistensi Eventory","category":"WORKSHOP","venue":"Lab Komputer","startAt":"2026-12-20T10:00","price":0,"quota":40}'
ID_FILE=$(mktemp)

{
echo "Uji failure/recovery Eventory  |  $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo

echo "[1] Persistensi data"
call POST /events "$TOKEN_O" "$NEW"; check "Buat acara" 201 "$CODE"
ID=$(json eventId); echo "$ID" > "$ID_FILE"
call PUT "/events/$ID" "$TOKEN_O" '{"status":"PUBLISHED"}'; check "Terbitkan acara" 200 "$CODE"
echo "Paksa cold start: ubah konfigurasi $FN supaya semua execution environment lama dibuang"
OLD_DESC=$(aws lambda get-function-configuration --function-name "$FN" --query Description --output text)
aws lambda update-function-configuration --function-name "$FN" --description "uji cold start $(date +%s)" >/dev/null && wait_fn
call GET "/events/$ID" -
check "Acara masih bisa dibaca setelah cold start" 200 "$CODE"
check "Judul acara sama persis" "Uji Persistensi Eventory" "$(json title)"
echo "Item di DynamoDB: $(aws dynamodb get-item --table-name "$EVENTS_TABLE" --key "{\"eventId\":{\"S\":\"$ID\"}}" \
  --query 'Item.[title.S,status.S,quota.N]' --output text)"

echo; echo "[2] Keamanan"
BAD="${TOKEN_O%?}"; if [ "${TOKEN_O: -1}" = A ]; then BAD+=B; else BAD+=A; fi
call PUT "/events/$ID" "$BAD" '{"title":"Diretas"}'
check "Token yang diubah 1 karakter ditolak API Gateway" 401 "$CODE"
call PUT "/events/$ID" "$TOKEN_O2" '{"title":"Diretas"}'
check "Penyelenggara lain tidak bisa mengubah acara" 403 "$CODE"
H=$(curl -s -o /dev/null -D - -X OPTIONS "$API_URL/events" -H 'Origin: https://situs-asing.example' \
  -H 'Access-Control-Request-Method: POST' | grep -ci '^access-control-allow-origin')
check "CORS: domain asing tidak diizinkan memanggil API" 0 "$H"

echo; echo "[3] Kegagalan dan pemulihan event-service"
echo "Simulasi gangguan: reserved concurrency $FN = 0 (Lambda menolak semua request)"
aws lambda put-function-concurrency --function-name "$FN" --reserved-concurrent-executions 0 >/dev/null
sleep 5
call GET /events -
if [ "$CODE" != 200 ]; then check "API gagal selama gangguan (bukan 200)" "$CODE" "$CODE"; else check "API gagal selama gangguan" "bukan 200" 200; fi
C=$(curl -s -o /dev/null -w '%{http_code}' "$WEBSITE_URL/")
check "Website statis tetap bisa dibuka (CloudFront + S3)" 200 "$C"
echo "Pemulihan: hapus batas concurrency"
aws lambda delete-function-concurrency --function-name "$FN"
sleep 5
call GET /events -;       check "API pulih" 200 "$CODE"
call GET "/events/$ID" -; check "Acara dari sebelum gangguan masih utuh" 200 "$CODE"

if [ "${SKIP_ALARM:-0}" != 1 ]; then
  echo; echo "[4] Monitoring: error Lambda memicu alarm"
  RES=$(mktemp)
  aws lambda invoke --function-name "$FN" --payload '{}' --cli-binary-format raw-in-base64-out "$RES" >/dev/null
  echo "Invoke dengan event rusak: $(head -c 120 "$RES")"; rm -f "$RES"
  STATE=""
  for _ in $(seq 1 24); do  # tunggu sampai 8 menit (periode alarm 5 menit)
    STATE=$(aws cloudwatch describe-alarms --alarm-names "$FN-errors" --query 'MetricAlarms[0].StateValue' --output text)
    [ "$STATE" = ALARM ] && break; sleep 20
  done
  check "Alarm $FN-errors berubah ke ALARM (email SNS terkirim)" ALARM "$STATE"
  echo "Alarm eventory-api-5xx: $(aws cloudwatch describe-alarms --alarm-names eventory-api-5xx --query 'MetricAlarms[0].StateValue' --output text)"
fi

echo; echo "Bersih-bersih"
aws lambda update-function-configuration --function-name "$FN" --description "${OLD_DESC/None/}" >/dev/null && wait_fn
echo; echo "Hasil: $PASS lulus, $FAIL gagal"
} | tee "$OUT"

aws lambda delete-function-concurrency --function-name "$FN" 2>/dev/null  # jaga-jaga kalau script terhenti di tengah
ID=$(cat "$ID_FILE"); rm -f "$ID_FILE"
[ -n "$ID" ] && aws dynamodb delete-item --table-name "$EVENTS_TABLE" --key "{\"eventId\":{\"S\":\"$ID\"}}"
for u in "$USER_O" "$USER_O2"; do
  aws cognito-idp admin-delete-user --user-pool-id "$USER_POOL_ID" --username "$u" 2>/dev/null
done
echo "Output tersimpan di docs/evidence/failure-recovery-output.txt"
