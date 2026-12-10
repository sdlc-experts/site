#!/usr/bin/env bash
# Publishes this repo to its S3 bucket and refreshes its CloudFront distribution.
# Run by .github/workflows/deploy.yml on every push to main (or by hand from an admin session).
#   bash infra/publish.sh
# It reads the bucket, key prefix and distribution from this repo's own stack's outputs, and touches nothing else.
set -euo pipefail
STACK="${STACK:-sdlc-site}"
REGION="${AWS_REGION:-eu-north-1}"
cd "$(dirname "$0")/.."

out() { aws cloudformation describe-stacks --region "$REGION" --stack-name "$STACK" \
  --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text; }
BUCKET="$(out BucketName)"; PREFIX="$(out Prefix)"; DIST="$(out DistributionId)"
[ "$PREFIX" = "None" ] && PREFIX=""
DEST="s3://$BUCKET/$PREFIX"
# DRYRUN=1 lists what would change and changes nothing.
DRY=(); [ "${DRYRUN:-}" = 1 ] && DRY=(--dryrun)

# What GitHub Pages would not serve, or should not be public: repo tooling and dotfiles.
EXCLUDES=(--exclude '.*' --exclude '*/.*' --exclude 'infra/*' --exclude 'CNAME' --exclude 'CLAUDE.md' --exclude 'README.md')
# Same browser cache time GitHub Pages used.
CACHE='public, max-age=600'

# Content types set explicitly (not guessed), by extension.
declare -A TYPES=(
  [html]='text/html; charset=utf-8' [css]='text/css; charset=utf-8' [js]='text/javascript; charset=utf-8'
  [json]='application/json; charset=utf-8' [md]='text/markdown; charset=utf-8' [txt]='text/plain; charset=utf-8'
  [xml]='application/xml; charset=utf-8' [svg]='image/svg+xml' [woff2]='font/woff2' [woff]='font/woff'
  [png]='image/png' [jpg]='image/jpeg' [jpeg]='image/jpeg' [webp]='image/webp' [gif]='image/gif' [ico]='image/x-icon'
  [mp4]='video/mp4' [webm]='video/webm' [vtt]='text/vtt; charset=utf-8' [pdf]='application/pdf'
  [webmanifest]='application/manifest+json'
)
for ext in "${!TYPES[@]}"; do
  if git ls-files -- "*.$ext" | grep -q .; then
    aws s3 sync . "$DEST" "${DRY[@]}" --no-progress "${EXCLUDES[@]}" --exclude '*' --include "*.$ext" \
      --exclude '.*' --exclude '*/.*' --exclude 'infra/*' --exclude 'CLAUDE.md' --exclude 'README.md' \
      --content-type "${TYPES[$ext]}" --cache-control "$CACHE"
  fi
done
# Everything else, and removal of files deleted from the repo.
aws s3 sync . "$DEST" "${DRY[@]}" --no-progress --delete "${EXCLUDES[@]}" --cache-control "$CACHE"

[ "${DRYRUN:-}" = 1 ] && exit 0
ID="$(aws cloudfront create-invalidation --distribution-id "$DIST" --paths '/*' --query Invalidation.Id --output text)"
echo "Published to $DEST; CloudFront invalidation $ID on $DIST"
