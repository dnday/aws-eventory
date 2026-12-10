#!/usr/bin/env bash
# Uji end-to-end: daftar/masuk (Cognito), 4 operasi CRUD lewat API Gateway, peran penyelenggara (grup Cognito),
# alur status acara, validasi, upload poster via S3 + CloudFront, lalu cek DynamoDB, Cognito, dan CloudWatch Logs.
# Output disimpan ke docs/evidence/smoke-test-output.txt.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$ROOT/.stack-outputs.env" ] || { echo "Jalankan scripts/deploy.sh dulu."; exit 1; }
# shellcheck disable=SC1091
source "$ROOT/.stack-outputs.env"
export AWS_DEFAULT_REGION="$REGION"
OUT="$ROOT/docs/evidence/smoke-test-output.txt"
COGNITO="https://cognito-idp.$REGION.amazonaws.com/"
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
cog() {  # cog <aksi Cognito> <body JSON> -> isi $CODE dan $BODY (token tidak dicetak)
  local res; res=$(curl -s -w '\n%{http_code}' -X POST "$COGNITO" -H 'content-type: application/x-amz-json-1.1' \
    -H "x-amz-target: AWSCognitoIdentityProviderService.$1" -d "$2")
  CODE=$(tail -n1 <<<"$res"); BODY=$(sed '$d' <<<"$res")
  echo "> cognito $1"; echo "< $CODE $(python3 -c 'import sys,json; print(json.loads(sys.argv[1]).get("__type","") or "sukses")' "$BODY" 2>/dev/null)"
}
json() { python3 -c 'import sys,json; print(json.loads(sys.argv[1])[sys.argv[2]])' "$BODY" "$1" 2>/dev/null; }
cred() { echo "{\"ClientId\":\"$CLIENT_ID\",\"Username\":\"$1\",\"Password\":\"$2\",\"UserAttributes\":[{\"Name\":\"email\",\"Value\":\"$1\"}]}"; }
login() {  # login <email> -> ID token
  curl -s -X POST "$COGNITO" -H 'content-type: application/x-amz-json-1.1' \
    -H 'x-amz-target: AWSCognitoIdentityProviderService.InitiateAuth' \
    -d "{\"ClientId\":\"$CLIENT_ID\",\"AuthFlow\":\"USER_PASSWORD_AUTH\",\"AuthParameters\":{\"USERNAME\":\"$1\",\"PASSWORD\":\"$PW\"}}" \
    | python3 -c 'import sys,json; print(json.load(sys.stdin).get("AuthenticationResult",{}).get("IdToken",""))'
}

# Tiga user uji: O = penyelenggara, O2 = penyelenggara lain, P = peserta biasa
PW="uji$(date +%s)a1"
STATE=$(mktemp)   # ID acara dan key poster uji, untuk dibersihkan di akhir
USER_O="smoke-org@eventory.test"; USER_O2="smoke-org2@eventory.test"; USER_P="smoke-peserta@eventory.test"
NEW='{"title":"Seminar Cloud Computing 2026","category":"SEMINAR","venue":"Auditorium Merapi","startAt":"2026-12-20T09:00","price":25000,"quota":150}'

{
echo "Smoke test Eventory  |  $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "API: $API_URL   Website: $WEBSITE_URL"
echo

echo "[1] Akun (Cognito) dan peran"
cog SignUp "$(cred "$USER_P" "$PW")";      check "Daftar akun peserta" 200 "$CODE"
cog SignUp "$(cred "$USER_P" "$PW")";      check "Daftar email yang sama ditolak" 400 "$CODE"
cog SignUp "$(cred "lemah@eventory.test" "pendek")"; check "Password lemah ditolak" 400 "$CODE"
cog SignUp "$(cred "$USER_O" "$PW")" >/dev/null; cog SignUp "$(cred "$USER_O2" "$PW")" >/dev/null
"$ROOT/scripts/add_organizer.sh" "$USER_O" >/dev/null; "$ROOT/scripts/add_organizer.sh" "$USER_O2" >/dev/null
cog InitiateAuth "{\"ClientId\":\"$CLIENT_ID\",\"AuthFlow\":\"USER_PASSWORD_AUTH\",\"AuthParameters\":{\"USERNAME\":\"$USER_P\",\"PASSWORD\":\"salah-password1\"}}"
check "Login dengan password salah ditolak" 400 "$CODE"
TOKEN_O=$(login "$USER_O"); TOKEN_O2=$(login "$USER_O2"); TOKEN_P=$(login "$USER_P")
[ -n "$TOKEN_P" ] && check "Login peserta (ID token Cognito)" ada ada || check "Login peserta (ID token Cognito)" ada kosong
call POST /events - "$NEW";            check "POST tanpa token ditolak API Gateway" 401 "$CODE"
call POST /events "bukan.token.asli" "$NEW"; check "POST dengan token palsu ditolak" 401 "$CODE"
call POST /events "$TOKEN_P" "$NEW";   check "POST oleh peserta biasa ditolak" 403 "$CODE"

echo; echo "[2] Create"
call POST /events "$TOKEN_O" "$NEW"
check "POST /events oleh penyelenggara" 201 "$CODE"
ID=$(json eventId); echo "event $ID" >> "$STATE"
call GET "/events/$ID" -;              check "Draf belum terlihat publik" 404 "$CODE"
call GET /me/events "$TOKEN_O";        check "GET /me/events (draf milik sendiri)" 200 "$CODE"

echo; echo "[3] Update dan alur status"
call PUT "/events/$ID" "$TOKEN_O" '{"status":"PUBLISHED","quota":200}'
check "Publikasikan acara" 200 "$CODE"
call PUT "/events/$ID" "$TOKEN_O2" '{"price":1}'
check "PUT oleh penyelenggara lain ditolak" 403 "$CODE"
call PUT "/events/$ID" "$TOKEN_O" '{"status":"DRAFT"}'
check "Kembali ke DRAFT ditolak" 409 "$CODE"

echo; echo "[4] Read (publik)"
call GET "/events/$ID" -;  check "GET /events/{id}" 200 "$CODE"
call GET /events -;        check "GET /events (katalog)" 200 "$CODE"

echo; echo "[5] Validasi"
call POST /events "$TOKEN_O" '{"title":"X","category":"SEMINAR","venue":"A","startAt":"2026-12-20T09:00","price":-5000,"quota":10}'
check "POST harga negatif" 400 "$CODE"

echo; echo "[6] Upload poster (media-service -> S3 -> CloudFront)"
call POST /uploads "$TOKEN_O" '{"contentType":"image/png"}'
check "POST /uploads (presigned URL)" 200 "$CODE"
UPLOAD_URL=$(json uploadUrl); PHOTO_URL=$(json photoUrl); echo "photo $(json key)" >> "$STATE"
IMG=$(mktemp); base64 -d > "$IMG" <<<"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
C=$(curl -s -o /dev/null -w '%{http_code}' -X PUT -H 'content-type: image/png' --data-binary "@$IMG" "$UPLOAD_URL"); rm -f "$IMG"
check "PUT poster ke S3 lewat presigned URL" 200 "$C"
sleep 2
C=$(curl -s -o /dev/null -w '%{http_code}' "$PHOTO_URL")
check "GET poster lewat CloudFront (HTTPS)" 200 "$C"
C=$(curl -s -o /dev/null -w '%{http_code}' "https://$PHOTO_BUCKET.s3.$REGION.amazonaws.com/${PHOTO_URL#*.net/}")
check "Akses langsung ke bucket S3 diblokir" 403 "$C"

echo; echo "[7] Delete"
call DELETE "/events/$ID" "$TOKEN_O";   check "Hapus acara yang sudah terbit ditolak" 409 "$CODE"
call PUT "/events/$ID" "$TOKEN_O" '{"status":"CANCELLED"}'
check "Batalkan acara" 200 "$CODE"
call POST /events "$TOKEN_O" "$NEW"; ID2=$(json eventId)
call DELETE "/events/$ID2" "$TOKEN_O";  check "DELETE draf" 204 "$CODE"
call GET "/events/$ID2" -;              check "GET setelah dihapus" 404 "$CODE"

echo; echo "[8] Website"
C=$(curl -s -o /dev/null -w '%{http_code}' "$WEBSITE_URL/")
check "Frontend lewat CloudFront" 200 "$C"

echo; echo "[9] Penyimpanan dan log"
echo "Acara di tabel DynamoDB    : $(aws dynamodb scan --table-name "$EVENTS_TABLE" --select COUNT --query Count --output text)"
echo "Akun di Cognito User Pool  : $(aws cognito-idp describe-user-pool --user-pool-id "$USER_POOL_ID" --query UserPool.EstimatedNumberOfUsers --output text)"
echo "Objek di bucket poster     : $(aws s3 ls "s3://$PHOTO_BUCKET/photos/" --recursive | wc -l)"
echo "Log event-service terakhir:"
aws logs tail /aws/lambda/eventory-event-service --since 10m 2>/dev/null | tail -n 4

echo; echo "Hasil: $PASS lulus, $FAIL gagal"
} | tee "$OUT"

# Bersihkan data uji: akun, acara yang dibatalkan, dan poster uji
for u in "$USER_O" "$USER_O2" "$USER_P"; do
  aws cognito-idp admin-delete-user --user-pool-id "$USER_POOL_ID" --username "$u" 2>/dev/null
done
while read -r kind value; do
  [ "$kind" = event ] && aws dynamodb delete-item --table-name "$EVENTS_TABLE" --key "{\"eventId\":{\"S\":\"$value\"}}"
  [ "$kind" = photo ] && aws s3 rm "s3://$PHOTO_BUCKET/$value" >/dev/null
done < "$STATE"
rm -f "$STATE"
echo "Output tersimpan di docs/evidence/smoke-test-output.txt"
