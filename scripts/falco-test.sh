#!/usr/bin/env bash
set -euo pipefail

kubectl run victim --image=public.ecr.aws/docker/library/busybox:1.37 -- sleep 600
kubectl wait --for=condition=Ready pod/victim --timeout=120s
sleep 20
kubectl exec victim -- cat /etc/shadow > /dev/null

for _ in $(seq 24); do
  logs=$(kubectl -n falco logs -l app.kubernetes.io/name=falco -c falco --tail=-1)
  if alert=$(grep "Sensitive file opened" <<<"$logs" | grep "cat /etc/shadow"); then
    echo "$alert"; echo "PASS: Falco reported the attack"; exit 0
  fi
  sleep 5
done
echo "::error::no Falco alert"; exit 1
