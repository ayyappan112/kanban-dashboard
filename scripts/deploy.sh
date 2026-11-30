#!/usr/bin/env bash
# Blue-green deploy on a single EC2 host.
# Host nginx (:80) -> active container on 127.0.0.1:3001 (blue) or :3002 (green).
# Usage: deploy.sh deploy <image:tag> | finalize | rollback
set -euo pipefail

STATE_DIR=/var/lib/kanban
UPSTREAM_CONF=/etc/nginx/kanban/active.conf
MEMORY=256m
CPUS=0.5
declare -A PORT=([blue]=3001 [green]=3002)

mkdir -p "$STATE_DIR"

active() { cat "$STATE_DIR/active" 2>/dev/null || echo none; }
other()  { if [[ "$1" == blue ]]; then echo green; else echo blue; fi; }  # none -> blue

switch_to() {
  local color="$1" backup
  backup=$(sudo cat "$UPSTREAM_CONF" 2>/dev/null || true)
  printf 'upstream kanban_app { server 127.0.0.1:%s; }\n' "${PORT[$color]}" | sudo tee "$UPSTREAM_CONF" >/dev/null
  if ! sudo /usr/sbin/nginx -t || ! sudo /usr/bin/systemctl reload nginx; then
    printf '%s\n' "$backup" | sudo tee "$UPSTREAM_CONF" >/dev/null || true
    return 1
  fi
}

wait_healthy() {
  local s
  for _ in $(seq 1 30); do
    s=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "kanban-$1" 2>/dev/null || echo missing)
    [[ "$s" == healthy ]] && return 0
    [[ "$s" == unhealthy || "$s" == missing ]] && return 1
    sleep 3
  done
  return 1
}

do_deploy() {
  local image="$1" cur new body
  cur=$(active); new=$(other "$cur")
  echo ">> active=$cur  candidate=$new  image=$image"

  docker pull "$image"
  docker rm -f "kanban-$new" >/dev/null 2>&1 || true
  docker run -d --name "kanban-$new" \
    --restart unless-stopped \
    --memory "$MEMORY" --memory-swap "$MEMORY" --cpus "$CPUS" --pids-limit 100 \
    --read-only --tmpfs /tmp --tmpfs /run \
    --cap-drop ALL --security-opt no-new-privileges \
    --health-interval 5s --health-start-period 5s \
    -p "127.0.0.1:${PORT[$new]}:8080" \
    "$image"

  if ! wait_healthy "$new"; then
    echo "!! candidate $new never became healthy"
    docker logs --tail 50 "kanban-$new" || true
    docker rm -f "kanban-$new" || true
    exit 1
  fi

  body=$(curl -fsS "http://127.0.0.1:${PORT[$new]}/") || { echo "!! curl failed"; docker rm -f "kanban-$new"; exit 1; }
  grep -qi '<!doctype html' <<<"$body" || { echo "!! unexpected response"; docker rm -f "kanban-$new"; exit 1; }

  switch_to "$new" || { echo "!! nginx switch failed"; docker rm -f "kanban-$new"; exit 1; }

  echo "$new" > "$STATE_DIR/active"
  if [[ "$cur" != none ]]; then echo "$cur" > "$STATE_DIR/previous"; else rm -f "$STATE_DIR/previous"; fi
  echo ">> traffic now on $new (old container kept for rollback)"
}

do_finalize() {
  local prev
  prev=$(cat "$STATE_DIR/previous" 2>/dev/null || true)
  if [[ -n "$prev" ]]; then docker rm -f "kanban-$prev" || true; fi
  rm -f "$STATE_DIR/previous"
  echo ">> finalized; active=$(active)"
}

do_rollback() {
  local cur prev
  cur=$(active); prev=$(cat "$STATE_DIR/previous" 2>/dev/null || true)
  if [[ -n "$prev" ]] && docker ps -a -q -f "name=^kanban-$prev$" | grep -q .; then
    docker start "kanban-$prev" >/dev/null 2>&1 || true
    switch_to "$prev"
    echo "$prev" > "$STATE_DIR/active"
    docker rm -f "kanban-$cur" || true
    rm -f "$STATE_DIR/previous"
    echo ">> ROLLED BACK to $prev"
  else
    docker rm -f "kanban-$(other "$cur")" >/dev/null 2>&1 || true
    echo ">> nothing to roll back; active=$cur still serving"
  fi
}

case "${1:-}" in
  deploy)   do_deploy "${2:?image required}" ;;
  finalize) do_finalize ;;
  rollback) do_rollback ;;
  *) echo "usage: $0 deploy <image>|finalize|rollback"; exit 2 ;;
esac
