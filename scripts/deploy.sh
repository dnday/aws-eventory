#!/usr/bin/env bash
# Deploy seluruh Eventory dari template.yaml (AWS SAM / CloudFormation), lalu upload frontend.
# Jalankan dari CloudShell atau terminal dengan AWS CLI:   ALERT_EMAIL=emailkamu@contoh.com ./scripts/deploy.sh
# Aman dijalankan ulang: CloudFormation hanya menerapkan perubahan.
set -euo pipefail

REGION="${REGION:-$(aws configure get region || echo us-east-1)}"
STACK="${STACK:-eventory}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export AWS_DEFAULT_REGION="$REGION"

if [ -z "${ALERT_EMAIL:-}" ]; then
  read -r -p "Email untuk notifikasi alarm: " ALERT_EMAIL
fi

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
ARTIFACTS="eventory-artifacts-${ACCOUNT_ID}-${REGION}"
echo "Account: $ACCOUNT_ID   Region: $REGION   Stack: $STACK"

# 1. Bucket untuk artefak deploy (kode Lambda yang di-zip)
if ! aws s3api head-bucket --bucket "$ARTIFACTS" >/dev/null 2>&1; then
  echo "[s3] membuat bucket artefak $ARTIFACTS"
  if [ "$REGION" = "us-east-1" ]; then
    aws s3api create-bucket --bucket "$ARTIFACTS" >/dev/null
  else
    aws s3api create-bucket --bucket "$ARTIFACTS" \
      --create-bucket-configuration LocationConstraint="$REGION" >/dev/null
  fi
  aws s3api put-public-access-block --bucket "$ARTIFACTS" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
fi

# 2. Package + deploy template (SAM transform dijalankan oleh CloudFormation)
mkdir -p "$ROOT/build"
echo "[cfn] package kode Lambda"
aws cloudformation package --template-file "$ROOT/template.yaml" \
  --s3-bucket "$ARTIFACTS" --s3-prefix "$STACK" \
  --output-template-file "$ROOT/build/packaged.yaml" >/dev/null

echo "[cfn] deploy stack $STACK (pertama kali sekitar 5-10 menit karena CloudFront)"
aws cloudformation deploy --template-file "$ROOT/build/packaged.yaml" --stack-name "$STACK" \
  --capabilities CAPABILITY_IAM CAPABILITY_AUTO_EXPAND \
  --parameter-overrides "AlertEmail=$ALERT_EMAIL" \
  --tags project=eventory \
  --no-fail-on-empty-changeset

# 3. Simpan output stack untuk script lain
out() {
  aws cloudformation describe-stacks --stack-name "$STACK" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text
}
API_URL=$(out ApiUrl)
WEBSITE_URL=$(out WebsiteUrl)
DIST_ID=$(out DistributionId)
FRONTEND_BUCKET=$(out FrontendBucketName)
CLIENT_ID=$(out UserPoolClientId)
cat > "$ROOT/.stack-outputs.env" <<EOF
REGION=$REGION
STACK=$STACK
API_URL=$API_URL
WEBSITE_URL=$WEBSITE_URL
DIST_ID=$DIST_ID
FRONTEND_BUCKET=$FRONTEND_BUCKET
PHOTO_BUCKET=$(out PhotoBucketName)
EVENTS_TABLE=$(out EventsTableName)
USER_POOL_ID=$(out UserPoolId)
CLIENT_ID=$CLIENT_ID
EOF

# 4. Upload frontend dengan config.js berisi alamat API dan Cognito
echo "[s3] upload frontend ke $FRONTEND_BUCKET"
TMP=$(mktemp -d)
cp "$ROOT"/frontend/* "$TMP/"
cat > "$TMP/config.js" <<EOF
window.APP_CONFIG = {
  apiUrl: "$API_URL",
  region: "$REGION",
  userPoolClientId: "$CLIENT_ID"
};
EOF
aws s3 sync "$TMP" "s3://$FRONTEND_BUCKET" --delete >/dev/null
rm -rf "$TMP"
aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*" >/dev/null
echo "[cloudfront] cache di-refresh"

echo
echo "Selesai."
echo "  Website : $WEBSITE_URL"
echo "  API     : $API_URL"
echo "  Dashboard CloudWatch: $(out DashboardUrl)"
echo "Cek inbox $ALERT_EMAIL dan klik 'Confirm subscription' dari AWS Notifications agar alarm terkirim."
echo "Jadikan akun penyelenggara: ./scripts/add_organizer.sh email@penyelenggara"
echo "Lanjutkan dengan: ./scripts/smoke_test.sh"
