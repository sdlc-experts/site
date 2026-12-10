#!/usr/bin/env bash
# Compares what visitors get from CloudFront with what GitHub Pages serves, and the Route 53 zone with
# GoDaddy's DNS, without touching DNS. Read only. Run from CloudShell (needs dig: sudo dnf install -y bind-utils).
#   bash infra/verify.sh
set -uo pipefail
REGION="${AWS_REGION:-eu-north-1}"
out() { aws cloudformation describe-stacks --region "$REGION" --stack-name "$1" \
  --query "Stacks[0].Outputs[?OutputKey=='$2'].OutputValue" --output text; }
CF="$(out sdlc-site DistributionDomain)"
ZONE_NS="$(out sdlc-dns NameServers | awk '{print $1}')"
GH_IP=185.199.108.153
D=sdlc-experts.com

# status, redirect target, content type, body hash
probe() { # via url [extra curl args]
  local via="$1" url="$2"; shift 2
  local host; host="$(echo "$url" | sed -E 's#https?://([^/]+).*#\1#')"
  local args=()
  case "$via" in
    direct) args=();;
    gh) args=(--resolve "$host:443:$GH_IP" --resolve "$host:80:$GH_IP");;
    cf) args=(--connect-to "$host:443:$CF:443" --connect-to "$host:80:$CF:80");;
  esac
  local tmp; tmp="$(mktemp)"
  local meta; meta="$(curl -sS -o "$tmp" -w '%{http_code} %{redirect_url} %{content_type}' "${args[@]}" "$@" "$url")"
  echo "$meta $(sha256sum < "$tmp" | cut -c1-12)"; rm -f "$tmp"
}

echo "== Pages: GitHub Pages vs CloudFront ($CF)"
PATHS=(/ /accessibility/ /ai-native-sdlc/ /coding-agent/ /core-sprint/ /privacy/ /thanks/ /video/
  /privacy /video '/core-sprint/?utm_source=x&gclid=y' /site.css /site.js /gtag.js /robots.txt /sitemap.xml
  /img/ /video/poster.jpg /video/share.jpg /video/sdlc-experts-promo.mp4 /no-such-page/ /no-such-file.css)
same=0; diff=0
for p in "${PATHS[@]}"; do
  a="$(probe gh "https://$D$p")"; b="$(probe cf "https://$D$p")"
  if [ "$a" = "$b" ]; then same=$((same+1)); echo "  same  $p  $b"; else diff=$((diff+1)); echo "  DIFF  $p"; echo "        pages: $a"; echo "        cf:    $b"; fi
done
echo "  $same same, $diff different"

echo "== Redirects on CloudFront"
for u in "http://$D/" "http://$D/privacy/" "https://www.$D/" "https://www.$D/core-sprint/?a=1" "http://www.$D/video"; do
  echo "  $u -> pages: $(probe gh "$u" | cut -d' ' -f1-2) | cf: $(probe cf "$u" | cut -d' ' -f1-2)"
done
echo "  video range request -> cf: $(probe cf "https://$D/video/sdlc-experts-promo.mp4" -r 0-1023 | cut -d' ' -f1,3)"
echo "  headers on / (cf):"; curl -sSI --connect-to "$D:443:$CF:443" "https://$D/" | grep -iE '^(strict-transport|x-content-type|x-frame|referrer-policy|cache-control|x-cache)' | sed 's/^/    /'

echo "== Design system: sdlc-experts.github.io/design vs CloudFront sdlc-experts.com/design"
for p in /design/ /design/v1/tokens.css /design/v1/components.css /design/v1/favicon.svg /design/v1/logo-mark.svg \
         /design/v1/fonts/bricolage-grotesque-latin-800-normal.woff2 /design/v1/fonts/instrument-sans-latin-400-normal.woff2 /design/v1; do
  a="$(probe direct "https://sdlc-experts.github.io$p")"; b="$(probe cf "https://$D$p")"
  if [ "$(echo "$a" | awk '{print $1,$NF}')" = "$(echo "$b" | awk '{print $1,$NF}')" ]; then echo "  same  $p  $b"; else echo "  DIFF  $p"; echo "        pages: $a"; echo "        cf:    $b"; fi
done
echo "  CORS on a font from lens's origin (cf): $(curl -sSI -H 'Origin: https://lens.sdlc-experts.com' --connect-to "$D:443:$CF:443" "https://$D/design/v1/fonts/instrument-sans-latin-400-normal.woff2" | grep -i '^access-control-allow-origin' | tr -d '\r')"

echo "== DNS: GoDaddy (ns33.domaincontrol.com) vs Route 53 ($ZONE_NS)"
q() { dig +short +norec "@$1" "$2" "$3" | sort | tr '\n' ' '; }
for rec in "$D MX" "$D TXT" "zmail._domainkey.$D TXT" "_dmarc.$D TXT" "lens.$D CNAME" \
           "_0a1a2c05810d2936217caa66fc9beb38.lens.$D CNAME" "_7a04bca92bab1341b5f1ca140e0d3cd1.$D CNAME" \
           "_e9e96e3df796011588658c18f7402bcc.www.$D CNAME" "$D A" "www.$D A" "$D CAA" "_domainconnect.$D CNAME"; do
  set -- $rec
  a="$(q ns33.domaincontrol.com "$1" "$2")"; b="$(q "$ZONE_NS" "$1" "$2")"
  if [ "$a" = "$b" ]; then echo "  same  $2 $1: $a"; else echo "  DIFF  $2 $1"; echo "        godaddy:  $a"; echo "        route53:  $b"; fi
done
