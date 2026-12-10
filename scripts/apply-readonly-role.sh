#!/usr/bin/env bash
# Switch MCP Toolbox from the postgres superuser to the read-only toolbox_reader
# role, then smoke-test through the gateway. Rolls back automatically on failure.
# No password is ever printed.
#
# Usage (Cloud Shell, from the repo root):
#   PROJECT=devfest-demo-2026 GATEWAY_URL=https://HOST/secure-agent bash scripts/apply-readonly-role.sh
set -euo pipefail
PROJECT="${PROJECT:?}"; REGION="${REGION:-us-central1}"; GATEWAY_URL="${GATEWAY_URL:?}"
INSTANCE="${INSTANCE:-devfest-db}"; DB="${DB:-supply_chain_db}"
SECRET="${SECRET:-toolbox-config}"; SERVICE="${SERVICE:-toolbox-scm}"

# 1. The Toolbox volume must follow the secret's "latest" version.
versions="$(gcloud run services describe "$SERVICE" --region="$REGION" --project="$PROJECT" --format=json \
  | python3 -c 'import json,sys;s=json.load(sys.stdin)["spec"]["template"]["spec"];print(" ".join(i.get("key","?") for v in s.get("volumes",[]) for i in v.get("secret",{}).get("items",[])))')"
echo "Mounted secret versions: ${versions:-none listed}"
for v in $versions; do
  [ "$v" = "latest" ] || { echo "Toolbox pins secret version $v; update this script first." >&2; exit 1; }
done

old_version="$(gcloud secrets versions list "$SECRET" --project="$PROJECT" --filter=state=enabled --sort-by=~createTime --limit=1 --format='value(name)')"
echo "Current $SECRET version: $old_version (rollback target)"

cfg="$(gcloud secrets versions access latest --secret="$SECRET" --project="$PROJECT")"
admin_pw="$(printf '%s' "$cfg" | python3 -c 'import sys,re;m=re.search(r"^\s*password:\s*\"?([^\"\n]+?)\"?\s*$",sys.stdin.read(),re.M);print(m.group(1) if m else "")')"
[ -n "$admin_pw" ] || { echo "No password found in $SECRET." >&2; exit 1; }
reader_pw="$(python3 -c 'import secrets;print(secrets.token_urlsafe(24))')"

# 2. Create the role through a local Cloud SQL proxy.
cloud-sql-proxy "$PROJECT:$REGION:$INSTANCE" --port 5433 >/tmp/proxy.log 2>&1 &
proxy=$!; trap 'kill $proxy 2>/dev/null || true' EXIT; sleep 4
PGPASSWORD="$admin_pw" psql "host=127.0.0.1 port=5433 user=postgres dbname=$DB" \
  -v ON_ERROR_STOP=1 -v reader_password="$reader_pw" -q -f docs/sql/readonly-role.sql
echo "Role toolbox_reader ready."

# 3. Check the role can read but not write.
PGPASSWORD="$reader_pw" psql "host=127.0.0.1 port=5433 user=toolbox_reader dbname=$DB" -tA \
  -c "SELECT count(*) FROM products" >/dev/null && echo "Read check: OK"
if PGPASSWORD="$reader_pw" psql "host=127.0.0.1 port=5433 user=toolbox_reader dbname=$DB" -q \
     -c "DELETE FROM products WHERE false" 2>/dev/null; then
  echo "Write check FAILED: role can write." >&2; exit 1
fi
echo "Write check: denied, as expected"

# 4. New secret version with the read-only user, then a new Toolbox revision.
new_cfg="$(printf '%s' "$cfg" | READER_PW="$reader_pw" python3 -c '
import os,re,sys
s=sys.stdin.read()
s=re.sub(r"^(\s*user:\s*).*$", r"\g<1>toolbox_reader", s, count=1, flags=re.M)
s=re.sub(r"^(\s*password:\s*).*$", lambda m: m.group(1)+"\""+os.environ["READER_PW"]+"\"", s, count=1, flags=re.M)
sys.stdout.write(s)')"
printf '%s' "$new_cfg" | gcloud secrets versions add "$SECRET" --project="$PROJECT" --data-file=- --quiet >/dev/null
new_version="$(gcloud secrets versions list "$SECRET" --project="$PROJECT" --sort-by=~createTime --limit=1 --format='value(name)')"
echo "Added $SECRET version $new_version"
gcloud run services update "$SERVICE" --region="$REGION" --project="$PROJECT" \
  --update-labels="config-version=$new_version" --quiet >/dev/null
echo "Toolbox redeployed. Smoke test in 20 s..."; sleep 20

# 5. Smoke test through the real gateway; roll back on failure.
status="$(curl -s -o /tmp/smoke.json -w '%{http_code}' "${GATEWAY_URL%/}/chat" -H 'Content-Type: application/json' \
  -d '{"message":"What is the inventory level for laptops?","user_id":"readonly-check","session_id":"readonly-check-'"$RANDOM$RANDOM"'"}')"
if [ "$status" = "200" ] && grep -q "ALLOW" /tmp/smoke.json; then
  echo "Smoke test: HTTP 200 with tool results. Toolbox now runs as toolbox_reader."
else
  echo "Smoke test failed (HTTP $status). Restoring the previous configuration..." >&2
  printf '%s' "$cfg" | gcloud secrets versions add "$SECRET" --project="$PROJECT" --data-file=- --quiet >/dev/null
  gcloud run services update "$SERVICE" --region="$REGION" --project="$PROJECT" \
    --update-labels="config-version=restored-$old_version" --quiet >/dev/null
  echo "Rolled back. Toolbox uses postgres again." >&2; exit 1
fi
