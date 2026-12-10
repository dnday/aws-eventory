"""event-service: CRUD acara di DynamoDB, di belakang API Gateway (HTTP API) + authorizer JWT Cognito."""
import base64, json, os, re, uuid
from datetime import datetime, timezone
import boto3
from boto3.dynamodb.conditions import Key
from botocore.exceptions import ClientError

table = boto3.resource("dynamodb").Table(os.environ["EVENTS_TABLE"])
ORGANIZER_GROUP = "penyelenggara"
CATEGORY = {"SEMINAR", "WORKSHOP", "KONSER", "LOMBA", "LAINNYA"}
STATUS = {"DRAFT", "PUBLISHED", "CANCELLED"}
NEXT_STATUS = {"DRAFT": {"DRAFT", "PUBLISHED"}, "PUBLISHED": {"PUBLISHED", "CANCELLED"}, "CANCELLED": set()}
FIELDS = ("title", "category", "venue", "startAt", "price", "quota",
          "description", "posterUrl", "organizerName", "status")
EVENT_ID = re.compile(r"[0-9a-f-]{36}")

def resp(code, body=None):
    return {"statusCode": code,
            "headers": {"Content-Type": "application/json"},
            "body": "" if body is None else json.dumps(body, default=int)}  # angka DynamoDB = Decimal

def caller(event):
    """(sub, is_organizer) dari klaim ID token Cognito yang sudah diverifikasi API Gateway; (None, False) jika tamu."""
    claims = (event["requestContext"].get("authorizer") or {}).get("jwt", {}).get("claims") or {}
    groups = str(claims.get("cognito:groups", "")).strip("[]").replace(",", " ").split()
    return claims.get("sub"), ORGANIZER_GROUP in groups

# ---------------------------------------------------------------- penyimpanan: tabel DynamoDB, kunci eventId
def load(event_id):
    """Item acara atau None."""
    if not event_id or not EVENT_ID.fullmatch(event_id):
        return None
    return table.get_item(Key={"eventId": event_id}).get("Item")

def save(item, expected_updated_at=None):
    """Tulis acara. expected_updated_at: tolak jika acara diubah request lain sejak dibaca (optimistic lock)."""
    if expected_updated_at is None:
        table.put_item(Item=item)
    else:
        table.put_item(Item=item, ConditionExpression="updatedAt = :u",
                       ExpressionAttributeValues={":u": expected_updated_at})

def query(index, key, value):
    """Semua acara di GSI index dengan key=value, urut startAt."""
    kwargs = {"IndexName": index, "KeyConditionExpression": Key(key).eq(value)}
    items = []
    while True:
        page = table.query(**kwargs)
        items += page["Items"]
        if "LastEvaluatedKey" not in page:
            return items
        kwargs["ExclusiveStartKey"] = page["LastEvaluatedKey"]

def invalid(body):
    if "category" in body and body["category"] not in CATEGORY:
        return "category tidak valid"
    if "status" in body and body["status"] not in STATUS:
        return "status harus DRAFT, PUBLISHED, atau CANCELLED"
    for k in ("title", "venue"):
        if k in body and not str(body[k]).strip():
            return f"{k} tidak boleh kosong"
    if "startAt" in body:
        try:
            datetime.fromisoformat(str(body["startAt"]))
        except ValueError:
            return "startAt harus format tanggal ISO, misalnya 2026-12-10T09:00"
    price = body.get("price", 0)
    if not isinstance(price, int) or isinstance(price, bool) or price < 0:
        return "price harus bilangan bulat >= 0 (0 berarti gratis)"
    quota = body.get("quota", 1)
    if not isinstance(quota, int) or isinstance(quota, bool) or quota < 1:
        return "quota harus bilangan bulat >= 1"
    return None

def lambda_handler(event, context):
    method = event["requestContext"]["http"]["method"]
    path = event["requestContext"]["http"].get("path", "")
    parts = path.strip("/").split("/")          # ["events"], ["events", id], atau ["me", "events"]
    event_id = parts[1] if parts[0] == "events" and len(parts) == 2 else None
    raw = event.get("body") or "{}"
    body = json.loads(base64.b64decode(raw) if event.get("isBase64Encoded") else raw)
    now = datetime.now(timezone.utc).isoformat()
    uid, is_organizer = caller(event)

    if parts not in (["events"], ["me", "events"]) and not event_id:
        return resp(404, {"message": "endpoint tidak ditemukan"})

    # acara milik penyelenggara yang login, termasuk draf
    if method == "GET" and parts == ["me", "events"]:
        if not uid:
            return resp(401, {"message": "login diperlukan"})
        return resp(200, query("byOrganizer", "organizerId", uid))

    # katalog publik: draf tidak ditampilkan
    if method == "GET" and not event_id:
        return resp(200, query("byStatus", "status", "PUBLISHED") + query("byStatus", "status", "CANCELLED"))

    if method == "GET":
        item = load(event_id)
        if not item or item.get("status") == "DRAFT":
            return resp(404, {"message": "acara tidak ditemukan"})
        return resp(200, item)

    if not uid:
        return resp(401, {"message": "login diperlukan"})

    if method == "POST" and not event_id:
        if not is_organizer:
            return resp(403, {"message": "hanya penyelenggara yang boleh membuat acara"})
        if not all(k in body for k in ("title", "category", "venue", "startAt", "price", "quota")):
            return resp(400, {"message": "title, category, venue, startAt, price, dan quota wajib diisi"})
        if invalid(body):
            return resp(400, {"message": invalid(body)})
        item = {k: body[k] for k in FIELDS if k in body and k != "status"}
        item.update(eventId=str(uuid.uuid4()), organizerId=uid, status="DRAFT", sold=0,
                    createdAt=now, updatedAt=now)
        table.put_item(Item=item, ConditionExpression="attribute_not_exists(eventId)")
        return resp(201, item)

    # PUT dan DELETE: hanya penyelenggara pemilik acara
    current = load(event_id)
    if not current:
        return resp(404, {"message": "acara tidak ditemukan"})
    if current.get("organizerId") != uid:
        return resp(403, {"message": "hanya penyelenggara acara ini yang boleh mengubah atau menghapus"})

    if method == "PUT":
        if invalid(body):
            return resp(400, {"message": invalid(body)})
        if current["status"] == "CANCELLED":
            return resp(409, {"message": "acara yang sudah dibatalkan tidak bisa diubah"})
        if "status" in body and body["status"] not in NEXT_STATUS[current["status"]]:
            return resp(409, {"message": f"status tidak bisa diubah dari {current['status']} ke {body['status']}"})
        if "quota" in body and body["quota"] < current.get("sold", 0):
            return resp(409, {"message": "quota tidak boleh lebih kecil dari tiket yang sudah terjual"})
        item = {**current, **{k: body[k] for k in FIELDS if k in body}, "updatedAt": now}
        try:  # tolak jika acara diubah request lain sejak dibaca (mencegah lost update)
            save(item, expected_updated_at=current["updatedAt"])
        except ClientError as e:
            if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
                return resp(409, {"message": "acara baru saja diubah, muat ulang lalu coba lagi"})
            raise
        return resp(200, item)

    if method == "DELETE":
        if current["status"] != "DRAFT":
            return resp(409, {"message": "hanya acara berstatus DRAFT yang bisa dihapus, batalkan acara yang sudah terbit"})
        try:  # kondisi dicek lagi di DynamoDB supaya acara yang baru diterbitkan tidak ikut terhapus
            table.delete_item(Key={"eventId": event_id}, ConditionExpression="#s = :d",
                              ExpressionAttributeNames={"#s": "status"}, ExpressionAttributeValues={":d": "DRAFT"})
        except ClientError as e:
            if e.response["Error"]["Code"] == "ConditionalCheckFailedException":
                return resp(409, {"message": "acara baru saja diterbitkan, muat ulang halaman"})
            raise
        return resp(204)

    return resp(405, {"message": "method tidak didukung"})
