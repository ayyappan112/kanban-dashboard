#!/usr/bin/env bash
# Simple deploy. Usage: deploy.sh <image:tag>
set -euo pipefail

IMAGE="${1:?image required}"
NAME=kanban-app

# 1. Puthu image pull (fail aana pazhaya container odikite irukum)
docker pull "$IMAGE"

# 2. Pazhaya container stop + remove (illana error ignore)
docker stop "$NAME" 2>/dev/null || true
docker rm "$NAME" 2>/dev/null || true

# 3. Puthu container run
docker run -d --name "$NAME" \
  --restart unless-stopped \
  --memory 256m --cpus 0.5 \
  -p 127.0.0.1:3001:8080 \
  "$IMAGE"

docker ps --filter "name=$NAME"
