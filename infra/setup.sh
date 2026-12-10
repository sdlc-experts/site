#!/usr/bin/env bash
# One-time (and safe to re-run) AWS setup of sdlc-experts.com's hosting. Run from an admin session in the
# sdlc-experts AWS account (for example AWS CloudShell in eu-north-1), never from a pipeline, after the
# design system's own setup (sdlc-experts/design: bash infra/setup.sh):
#   bash infra/setup.sh
#   1. requests the certificate for sdlc-experts.com and www in us-east-1 (CloudFront requires that region)
#      and stops, printing its validation records, until it is issued;
#   2. creates or updates the sdlc-site stack (bucket, CloudFront, GitHub deploy role) and publishes once;
#   3. creates or updates the sdlc-dns stack (the Route 53 zone) and prints its nameservers.
# It reads the sdlc-design stack and never changes it, and never touches lens's stacks.
set -euo pipefail
REGION="${AWS_REGION:-eu-north-1}"
DOMAIN=sdlc-experts.com
cd "$(dirname "$0")/.."

acm() { aws --region us-east-1 acm "$@"; }
out() { aws cloudformation describe-stacks --region "$REGION" --stack-name "$1" \
  --query "Stacks[0].Outputs[?OutputKey=='$2'].OutputValue" --output text; }

# 1. Certificate.
CERT="$(acm list-certificates --certificate-statuses ISSUED PENDING_VALIDATION \
  --query "CertificateSummaryList[?DomainName=='$DOMAIN'].CertificateArn | [0]" --output text)"
if [ "$CERT" = "None" ] || [ -z "$CERT" ]; then
  CERT="$(acm request-certificate --domain-name "$DOMAIN" --subject-alternative-names "www.$DOMAIN" \
    --validation-method DNS --tags Key=app,Value=site --query CertificateArn --output text)"
  echo "Requested certificate $CERT"; sleep 15
fi
validation() { # domain -> "name value"
  acm describe-certificate --certificate-arn "$CERT" \
    --query "Certificate.DomainValidationOptions[?DomainName=='$1'].ResourceRecord.[Name,Value] | [0]" --output text; }
read -r APEX_NAME APEX_VALUE <<<"$(validation "$DOMAIN")"
read -r WWW_NAME WWW_VALUE <<<"$(validation "www.$DOMAIN")"
STATUS="$(acm describe-certificate --certificate-arn "$CERT" --query Certificate.Status --output text)"
echo "Certificate $CERT: $STATUS"
if [ "$STATUS" != "ISSUED" ]; then
  echo "Add these CNAME records at the domain's current DNS, then re-run:"
  echo "  $APEX_NAME -> $APEX_VALUE"
  [ "$WWW_NAME" != "$APEX_NAME" ] && echo "  $WWW_NAME -> $WWW_VALUE"
  exit 2
fi

# 2. The site.
DESIGN="$(out sdlc-design DistributionDomain)"
aws cloudformation deploy --region "$REGION" --stack-name sdlc-site \
  --template-file infra/site.yml --capabilities CAPABILITY_NAMED_IAM --tags app=site \
  --parameter-overrides "CertificateArn=$CERT" "DesignDistributionDomain=$DESIGN" \
  --no-fail-on-empty-changeset
bash infra/publish.sh

# 3. DNS.
aws cloudformation deploy --region "$REGION" --stack-name sdlc-dns \
  --template-file infra/dns.yml --tags app=dns \
  --parameter-overrides "SiteDistributionDomain=$(out sdlc-site DistributionDomain)" \
    "SiteCertValidationName=$APEX_NAME" "SiteCertValidationValue=$APEX_VALUE" \
    "WwwCertValidationName=$WWW_NAME" "WwwCertValidationValue=$WWW_VALUE" \
  --no-fail-on-empty-changeset
for s in sdlc-site sdlc-dns; do
  aws cloudformation describe-stacks --region "$REGION" --stack-name "$s" \
    --query 'Stacks[0].Outputs[].[OutputKey,OutputValue]' --output text
done
