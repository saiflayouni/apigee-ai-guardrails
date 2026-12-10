#!/usr/bin/env bash
# Export the deployed /secure-agent proxy, harden it, import it as a new
# revision and deploy it. The previous revision stays available for rollback.
#
# Changes applied to the exported bundle:
#   1. prepare-armor.js: reject prompts longer than MAX_CHARS (HTTP 400 via
#      RF-InvalidInput), so no prompt is only partly inspected by Model Armor.
#   2. SA-SpikeArrest: per-client-IP rate limit at the start of the flow.
#
# Usage (Cloud Shell):  ORG=devfest-demo-2026 ENV=eval bash scripts/update-gateway.sh
set -euo pipefail

ORG="${ORG:?Set ORG to the Apigee organization}"
ENV="${ENV:-eval}"
PROXY="${PROXY:-secure-agent}"
MAX_CHARS="${MAX_CHARS:-4000}"
RATE="${RATE:-60pm}"
API="https://apigee.googleapis.com/v1/organizations/$ORG"
TOKEN="$(gcloud auth print-access-token)"
AUTH=(-H "Authorization: Bearer $TOKEN")

current="$(curl -sf "${AUTH[@]}" "$API/environments/$ENV/apis/$PROXY/deployments" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["deployments"][0]["revision"])')"
echo "Deployed revision: $current"
# Reuse the deployment's service account (needed by GoogleAccessToken callouts).
sa="$(curl -sf "${AUTH[@]}" "$API/environments/$ENV/apis/$PROXY/revisions/$current/deployments" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin).get("serviceAccount","").split("/")[-1])')"
echo "Service account: ${sa:-none}"

work="$(mktemp -d)"
curl -sf "${AUTH[@]}" "$API/apis/$PROXY/revisions/$current?format=bundle" -o "$work/current.zip"
mkdir -p "$work/export" && (cd "$work/export" && unzip -q ../current.zip)
cp -r "$work/export" "${EXPORT_DIR:-./apigee-export-rev$current}"   # keep a copy to commit
cd "$work/export/apiproxy"

python3 - "$MAX_CHARS" "$RATE" <<'PY'
import re, sys
max_chars, rate = sys.argv[1], sys.argv[2]

js = "resources/jsc/prepare-armor.js"
s = open(js).read()
old = 'body.message.trim()) {'
if "MAX_PROMPT_CHARS" not in s:
    assert old in s, "prepare-armor.js changed: update this script"
    s = "var MAX_PROMPT_CHARS = %s;\n" % max_chars + s.replace(
        old, 'body.message.trim() &&\n      body.message.length <= MAX_PROMPT_CHARS) {')
    open(js, "w").write(s)

open("policies/SA-SpikeArrest.xml", "w").write(f"""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<SpikeArrest continueOnError="false" enabled="true" name="SA-SpikeArrest">
    <DisplayName>SA-SpikeArrest</DisplayName>
    <Identifier ref="client.ip"/>
    <Rate>{rate}</Rate>
    <UseEffectiveCount>true</UseEffectiveCount>
</SpikeArrest>
""")

pe = "proxies/default.xml"
s = open(pe).read()
if "SA-SpikeArrest" not in s:
    s = re.sub(r'(<PreFlow name="PreFlow">\s*)<Request/>',
               r'\1<Request>\n      <Step>\n        <Name>SA-SpikeArrest</Name>\n      </Step>\n    </Request>',
               s, count=1)
    assert "SA-SpikeArrest" in s, "PreFlow layout changed: update this script"
    open(pe, "w").write(s)

top = [f for f in __import__("os").listdir(".") if f.endswith(".xml")][0]
s = open(top).read()
if "<Policy>SA-SpikeArrest</Policy>" not in s:
    s = s.replace("<Policies>", "<Policies>\n        <Policy>SA-SpikeArrest</Policy>", 1)
    open(top, "w").write(s)
print("bundle patched")
PY

cd "$work/export" && zip -qr "$work/new.zip" apiproxy
new="$(curl -sf "${AUTH[@]}" -X POST "$API/apis?action=import&name=$PROXY" \
  -F "file=@$work/new.zip" | python3 -c 'import json,sys; print(json.load(sys.stdin)["revision"])')"
echo "Imported revision: $new"

curl -sf "${AUTH[@]}" -X POST \
  "$API/environments/$ENV/apis/$PROXY/revisions/$new/deployments?override=true${sa:+&serviceAccount=$sa}" >/dev/null
echo "Deploying revision $new to $ENV (rollback: redeploy revision $current)."
for i in $(seq 1 60); do
  state="$(curl -sf "${AUTH[@]}" "$API/environments/$ENV/apis/$PROXY/revisions/$new/deployments" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin).get("state",""))')"
  echo "  state: $state"; [ "$state" = "READY" ] && break; sleep 5
done
