#!/usr/bin/env bash
# Fetch Dependabot alerts of this repository (read-only) and reduce them to the
# fields needed for triage.
#
# Usage: fetch-alerts.sh [STATE] [SEVERITY]
#   STATE     open (default) | fixed | dismissed | auto_dismissed, comma-separated
#   SEVERITY  e.g. critical,high (default: all)
#
# Writes tmp/dependabot/alerts-raw.json and tmp/dependabot/alerts.json and prints
# the reduced alerts to stdout. Only GET requests are issued.
set -euo pipefail

STATE="${1:-open}"
SEVERITY="${2:-}"

cd "$(git rev-parse --show-toplevel)"

REPO=$(git remote get-url origin | sed -E 's#^(https://github\.com/|git@github\.com:)##; s#\.git$##; s#/$##')
OUT=tmp/dependabot
mkdir -p "$OUT"

if ! command -v gh >/dev/null 2>&1; then
  echo "error: gh (GitHub CLI) is not installed. Rebuild the devcontainer." >&2
  exit 2
fi

args=(--method GET -f "state=$STATE" -f per_page=100)
if [ -n "$SEVERITY" ]; then
  args+=(-f "severity=$SEVERITY")
fi

gh api "repos/$REPO/dependabot/alerts" "${args[@]}" --paginate --slurp \
  | jq 'add // []' > "$OUT/alerts-raw.json"

jq '[ .[] | {
  number,
  state,
  package: .security_vulnerability.package.name,
  ecosystem: .security_vulnerability.package.ecosystem,
  manifest_path: .dependency.manifest_path,
  scope: .dependency.scope,
  relationship: .dependency.relationship,
  severity: .security_advisory.severity,
  ghsa_id: .security_advisory.ghsa_id,
  cve_id: .security_advisory.cve_id,
  summary: .security_advisory.summary,
  vulnerable_version_range: .security_vulnerability.vulnerable_version_range,
  first_patched_version: .security_vulnerability.first_patched_version.identifier,
  epss_percentage: (.security_advisory.epss | if type == "array" then .[0] else . end | .percentage? // null),
  html_url
} ]' "$OUT/alerts-raw.json" > "$OUT/alerts.json"

echo "# $REPO: $(jq length "$OUT/alerts.json") alert(s), state=$STATE${SEVERITY:+, severity=$SEVERITY}" >&2
cat "$OUT/alerts.json"
