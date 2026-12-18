#!/usr/bin/env bash
set -euo pipefail

SKILL_ID="049"
SKILL_SLUG="api-graceful-shutdown-healthchecks"
REPO_URL="https://github.com/vbc-official/api-graceful-shutdown-healthchecks.git"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

show_help() {
  cat <<EOF
Usage: bash scripts/quickstart.sh [--info | --inputs | --checklist | --template FILE | --validate FILE | --install DIR]
Skill: [${SKILL_ID}] ${SKILL_SLUG}
EOF
}

show_info() {
  printf 'Skill ID: %s\n' "${SKILL_ID}"
  printf 'Slug:     %s\n' "${SKILL_SLUG}"
  printf 'Repo:     %s\n' "${REPO_URL}"
}

show_inputs() {
  printf 'Required inputs for %s:\n' "${SKILL_SLUG}"
  printf '  - %s: %s\n' "Orchestrator" "Kubernetes (Pod lifecycle, preStop hook, terminationGracePeriodSeconds) or ECS/systemd."
  printf '  - %s: %s\n' "Runtime Stack" "Node.js (Fastify/Express), Python (Uvicorn/Gunicorn), or Go (http.Server.Shutdown)."
  printf '  - %s: %s\n' "Dependencies" "PostgreSQL pool, Redis client, Kafka/queue consumers, and OTel batch exporters."
  printf '  - %s: %s\n' "Load Balancer" "ALB/Nginx/Envoy keep-alive idle timeout and deregistration delay."
}

show_checklist() {
  printf 'Verification checklist for %s:\n' "${SKILL_SLUG}"
  printf '%s\n' "1. [ ] Distinct /healthz (liveness) and /readyz (readiness with draining state) endpoints."
  printf '%s\n' "2. [ ] Ordered SIGTERM shutdown handler draining HTTP, workers, DB/Redis, and OTel."
  printf '%s\n' "3. [ ] Aligned HTTP keepAliveTimeout exceeding upstream proxy idle timeout."
  printf '%s\n' "4. [ ] Rolling-deploy load test confirming zero dropped requests / 502s."
}

MODE="${1:---info}"
case "${MODE}" in
  --help|-h) show_help ;;
  --info) show_info ;;
  --inputs) show_inputs ;;
  --checklist) show_checklist ;;
  --playbook)
    printf 'Workflow Playbook for %s:\n' "${SKILL_SLUG}"
  printf '%s\n' "1. Separate Liveness and Readiness Endpoints"
  printf '   - %s\n' "Implement GET /healthz (liveness): fast, dependency-free 200 OK checking only process responsiveness."
  printf '   - %s\n' "Implement GET /readyz (readiness): checks critical local state and shallow dependency pings (SELECT 1, Redis PING) with short timeouts (<= 1s), returning 503 when draining."
  printf '%s\n' "2. Handle SIGTERM and Load Balancer Propagation Delay"
  printf '   - %s\n' "On SIGTERM/SIGINT, immediately flip isDraining = true so /readyz returns 503 Service Unavailable."
  printf '   - %s\n' "Wait a short pre-drain propagation window (or use Kubernetes lifecycle.preStop sleep 5s) so kube-proxy/ALB removes the endpoint before closing sockets."
  printf '%s\n' "3. Drain In-Flight HTTP Requests and Workers"
  printf '   - %s\n' "Call server.close() / httpServer.Shutdown(ctx) to stop accepting new connections while allowing active requests to finish."
  printf '   - %s\n' "Pause background queue consumers and wait for active jobs to complete or checkpoint."
  printf '%s\n' "4. Close Pools and Flush Telemetry in Order"
  printf '   - %s\n' "After HTTP/workers drain, close DB pools, Redis connections, and flush OpenTelemetry span/metric processors."
  printf '   - %s\n' "Enforce a hard timeout guard (for example, 25s when terminationGracePeriodSeconds is 30s) and exit with code 0 on clean drain or 1 on forced timeout."
  printf '%s\n' "5. Align Server Keep-Alive Timeouts with Load Balancer"
  printf '   - %s\n' "Set backend HTTP keepAliveTimeout slightly higher than the upstream ALB/Nginx idle timeout (for example, 65s vs 60s ALB) to prevent race-condition 502s."
  printf '   - %s\n' "Set headersTimeout slightly above keepAliveTimeout (for example, 66s) and run a rolling-deploy load test to verify zero dropped connections."
    printf '\nRules & Guardrails:\n'
  printf '  * %s\n' "Server keepAliveTimeout > Load Balancer idle_timeout (for example, ALB 60s -> App keepAliveTimeout 65s)."
  printf '  * %s\n' "NEVER check external third-party APIs or non-critical dependencies inside /healthz (liveness); doing so causes cascading pod restarts."
  printf '  * %s\n' "Always register SIGTERM handling once (idempotent guard) so duplicate signals do not abort draining prematurely."
    ;;
  --template)
    OUT_FILE="${2:-input-template.json}"
    if command -v python >/dev/null 2>&1; then python "${SCRIPT_DIR}/run_skill.py" --template "${OUT_FILE}"; else node "${SCRIPT_DIR}/validate_skill.js" --template "${OUT_FILE}"; fi
    ;;
  --validate)
    IN_FILE="${2:?Missing input JSON file path}"
    if command -v python >/dev/null 2>&1; then python "${SCRIPT_DIR}/run_skill.py" --validate "${IN_FILE}"; else node "${SCRIPT_DIR}/validate_skill.js" --validate "${IN_FILE}"; fi
    ;;
  --install)
    TARGET_DIR="${2:-.agents/skills/${SKILL_SLUG}}"
    git clone "${REPO_URL}" "${TARGET_DIR}"
    ;;
  *)
    show_help
    exit 1
    ;;
esac
