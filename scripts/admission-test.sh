#!/usr/bin/env bash
# Needs: IMAGE, UNSIGNED, WRONGKEY, GH_TOKEN and the GitHub Actions default variables.
set -euo pipefail

export SERVER="$GITHUB_SERVER_URL" REPOSITORY="${GITHUB_REPOSITORY,,}" REPOSITORY_CASE="$GITHUB_REPOSITORY"
render() { envsubst '${IMAGE} ${SERVER} ${REPOSITORY} ${REPOSITORY_CASE}' < "$1"; }

kubectl create namespace demo
for ns in demo kyverno; do
  kubectl -n "$ns" create secret docker-registry ghcr \
    --docker-server=ghcr.io --docker-username="$GITHUB_ACTOR" --docker-password="$GH_TOKEN"
done
kubectl -n demo create secret generic app-secret --from-literal=api-key="$(openssl rand -hex 24)"
for policy in k8s/policies/*.yaml; do render "$policy" | kubectl apply -f -; done

# A compliant pod where only the image changes, so a rejection is about the image.
pod() { # name image [init-image]
  cat <<YAML
apiVersion: v1
kind: Pod
metadata: { name: $1, namespace: demo }
spec:
  automountServiceAccountToken: false
  securityContext: { runAsNonRoot: true, runAsUser: 10001, seccompProfile: { type: RuntimeDefault } }
YAML
  if [ -n "${3:-}" ]; then
    printf '  initContainers:\n    - { name: init, image: "%s", command: ["true"], %s }\n' "$3" "$SAFE"
  fi
  printf '  containers:\n    - { name: app, image: "%s", %s }\n' "$2" "$SAFE"
}
SAFE='securityContext: { allowPrivilegeEscalation: false, readOnlyRootFilesystem: true, capabilities: { drop: ["ALL"] } }, resources: { limits: { cpu: 100m, memory: 128Mi } }'

denied() { # title expected-message manifest
  local out
  if out=$(echo "$3" | kubectl apply --dry-run=server -f - 2>&1); then
    echo "::error::$1 was ALLOWED"; return 1
  fi
  echo "$out"
  grep -qi -- "$2" <<<"$out" || { echo "::error::$1 was rejected for another reason"; return 1; }
  echo "PASS: $1 rejected"
}

# Policies take a moment to become active: wait quietly until each one rejects something.
SIG="not signed by our pipeline"
ROOT=$(pod t-root "$IMAGE" | sed 's/runAsNonRoot: true, runAsUser: 10001, //')
wait_for() { # expected-message manifest
  local out
  for _ in $(seq 40); do
    # kubectl exits non-zero on a rejection, so capture first (pipefail would hide the match).
    out=$(echo "$2" | kubectl apply --dry-run=server -f - 2>&1) || true
    if grep -q -- "$1" <<<"$out"; then return 0; fi
    sleep 5
  done
  echo "::error::policy never became active: $1"; return 1
}
wait_for "$SIG" "$(pod t-unsigned "$UNSIGNED")"
wait_for "our registry" "$(pod t-registry docker.io/library/nginx:latest)"
wait_for "non-root" "$ROOT"

# The rejections below only mean something if a good image is accepted.
pod t-signed "$IMAGE" | kubectl apply --dry-run=server -f -
echo "PASS: signed image accepted"

denied "unsigned image"              "$SIG" "$(pod t-unsigned "$UNSIGNED")"
denied "image signed by a stranger"  "$SIG" "$(pod t-wrongkey "$WRONGKEY")"
denied "unsigned init container"     "$SIG" "$(pod t-init "$IMAGE" "$UNSIGNED")"
denied "image from another registry" "our registry" "$(pod t-registry docker.io/library/nginx:latest)"
denied "root pod"                    "non-root" "$ROOT"

render k8s/deployment.yaml | kubectl apply -f -
kubectl -n demo rollout status deploy/trains-api --timeout=180s
echo "PASS: signed image with SBOM is running"

# kubectl debug must not be a way around the signature check.
running=$(kubectl -n demo get pod -l app=trains-api -o jsonpath='{.items[0].metadata.name}')
if out=$(kubectl -n demo debug "$running" --image="$UNSIGNED" --profile=restricted 2>&1); then
  echo "::error::unsigned debug container was ALLOWED"; exit 1
fi
echo "$out"
grep -q -- "$SIG" <<<"$out" || { echo "::error::debug container rejected for another reason"; exit 1; }
echo "PASS: unsigned debug container rejected"
kubectl -n demo get pods -o wide
