#!/usr/bin/env bash
# Push a set of live demo agents to boring.notch (127.0.0.1:47821).
set -euo pipefail
BASE="http://127.0.0.1:${BORING_NOTCH_AGENTS_PORT:-47821}/agents"

post() {
  local id="$1" json="$2"
  curl -sf -X POST "${BASE}/${id}" -H 'Content-Type: application/json' -d "$json" >/dev/null
}

post "claude-notch"  '{"name":"boring.notch","status":"asking","summary":"Allow edit to ContentView.swift?","source":"claude","species":"dragon"}'
post "pi-assistant"  '{"name":"grafana-assistant","status":"unread","summary":"PR checks green","source":"pi","species":"cat"}'
post "claude-orbit"  '{"name":"ha-orbit","status":"working","summary":"Running tests…","source":"claude","species":"duck"}'
post "pi-brain"      '{"name":"2ndbrain","status":"sleeping","summary":"Waiting for prompt","source":"pi","species":"capybara"}'
post "codex-infra"   '{"name":"deployment_tools","status":"parked","summary":"Parked on terraform plan","source":"codex","species":"owl"}'

echo "Pushed 5 agents to ${BASE}"
