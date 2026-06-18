#!/usr/bin/env bash
#
# health-check.sh — verifies a Helm release is healthy before allowing
# the CI/CD pipeline to promote a canary deployment to full rollout.
#
# Usage: ./health-check.sh <release-name> <namespace>

set -euo pipefail

RELEASE_NAME="$1"
NAMESPACE="$2"
MAX_RETRIES=10
RETRY_INTERVAL_SECONDS=15

echo "Checking rollout status for release: ${RELEASE_NAME} in namespace: ${NAMESPACE}"

attempt=1
while [ "$attempt" -le "$MAX_RETRIES" ]; do
  ready_replicas=$(kubectl get deployment "${RELEASE_NAME}-platform-service" \
    --namespace "$NAMESPACE" \
    -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")

  desired_replicas=$(kubectl get deployment "${RELEASE_NAME}-platform-service" \
    --namespace "$NAMESPACE" \
    -o jsonpath='{.spec.replicas}' 2>/dev/null || echo "1")

  if [ "$ready_replicas" = "$desired_replicas" ] && [ "$ready_replicas" != "0" ]; then
    echo "Canary is healthy: ${ready_replicas}/${desired_replicas} replicas ready."

    # Check for recent pod restarts, which can indicate crash-looping
    # even if the pod is currently reporting ready.
    restart_count=$(kubectl get pods \
      --namespace "$NAMESPACE" \
      -l "app.kubernetes.io/instance=${RELEASE_NAME}" \
      -o jsonpath='{.items[*].status.containerStatuses[*].restartCount}' | tr ' ' '\n' | sort -rn | head -1)

    if [ "${restart_count:-0}" -gt 0 ]; then
      echo "Warning: canary pods have restarted ${restart_count} time(s). Failing health check."
      exit 1
    fi

    echo "No unexpected restarts detected. Health check passed."
    exit 0
  fi

  echo "Attempt ${attempt}/${MAX_RETRIES}: ${ready_replicas}/${desired_replicas} replicas ready. Retrying in ${RETRY_INTERVAL_SECONDS}s..."
  sleep "$RETRY_INTERVAL_SECONDS"
  attempt=$((attempt + 1))
done

echo "Health check failed: canary did not become healthy within the timeout window."
exit 1
