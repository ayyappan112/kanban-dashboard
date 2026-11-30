#!/usr/bin/env bash
# Deployment counts as successful only if ALL checks pass.
set -euo pipefail
cur=$(cat /var/lib/kanban/active)
c="kanban-$cur"

echo "== docker ps";  docker ps --filter "name=kanban-"
[[ "$(docker inspect -f '{{.State.Running}}' "$c")" == true ]]      || { echo "FAIL: not running"; exit 1; }
[[ "$(docker inspect -f '{{.State.Health.Status}}' "$c")" == healthy ]] || { echo "FAIL: HEALTHCHECK not healthy"; exit 1; }
echo "== limits"; docker inspect -f 'memory={{.HostConfig.Memory}} nanocpus={{.HostConfig.NanoCpus}} user={{.Config.User}}' "$c"
echo "== curl via public entrypoint (nginx :80)"
curl -fsS http://127.0.0.1/healthz | grep -q '^ok$'                 || { echo "FAIL: /healthz"; exit 1; }
curl -fsS http://127.0.0.1/ | grep -qi '<!doctype html'             || { echo "FAIL: app root"; exit 1; }
echo "ALL CHECKS PASSED ($c)"
