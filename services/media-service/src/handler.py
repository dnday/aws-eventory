"""media-service: membuat presigned URL supaya browser bisa upload poster acara langsung ke S3."""
import json, os, uuid
import boto3
from botocore.config import Config

# endpoint regional: bucket baru di luar us-east-1 dialihkan (307) jika lewat endpoint global s3.amazonaws.com
REGION = os.environ.get("AWS_REGION", "us-east-1")
s3 = boto3.client("s3", region_name=REGION, endpoint_url=f"https://s3.{REGION}.amazonaws.com",
                  config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}))
BUCKET = os.environ["PHOTO_BUCKET"]
BASE_URL = os.environ["PHOTO_BASE_URL"].rstrip("/")
TYPES = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}
EXPIRES = 300  # detik

def resp(code, body):
    return {"statusCode": code, "headers": {"Content-Type": "application/json"}, "body": json.dumps(body)}

def caller(event):
    """sub dari klaim ID token Cognito yang sudah diverifikasi authorizer JWT API Gateway; None jika tidak ada."""
    return ((event["requestContext"].get("authorizer") or {}).get("jwt", {}).get("claims") or {}).get("sub")

def lambda_handler(event, context):
    uid = caller(event)
    if not uid:
        return resp(401, {"message": "login diperlukan"})
    body = json.loads(event.get("body") or "{}")
    content_type = body.get("contentType")
    if content_type not in TYPES:
        return resp(400, {"message": "contentType harus image/jpeg, image/png, atau image/webp"})

    key = f"photos/{uid}/{uuid.uuid4()}.{TYPES[content_type]}"
    upload_url = s3.generate_presigned_url(
        "put_object",
        Params={"Bucket": BUCKET, "Key": key, "ContentType": content_type},
        ExpiresIn=EXPIRES)
    return resp(200, {"uploadUrl": upload_url, "photoUrl": f"{BASE_URL}/{key}",
                      "key": key, "expiresIn": EXPIRES})
