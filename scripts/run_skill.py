#!/usr/bin/env python3
"""Python runner and input validator for api-graceful-shutdown-healthchecks."""

import argparse
import json
import sys
from pathlib import Path
from typing import Any, Dict, List

SKILL_SPEC: Dict[str, Any] = json.loads(r"""{
  "id": "049",
  "slug": "api-graceful-shutdown-healthchecks",
  "title": "Graceful Shutdown, Connection Draining, and Liveness/Readiness Probes",
  "description": "Implements zero-downtime deployment lifecycle handling with distinct liveness/readiness probes, SIGTERM connection draining, HTTP keep-alive coordination, and clean pool teardown.",
  "category": "Backend & API Architecture",
  "language": "en",
  "nd30Compliant": false,
  "inputsRequired": [
    {
      "field": "Orchestrator",
      "detail": "Kubernetes (Pod lifecycle, preStop hook, terminationGracePeriodSeconds) or ECS/systemd."
    },
    {
      "field": "Runtime Stack",
      "detail": "Node.js (Fastify/Express), Python (Uvicorn/Gunicorn), or Go (http.Server.Shutdown)."
    },
    {
      "field": "Dependencies",
      "detail": "PostgreSQL pool, Redis client, Kafka/queue consumers, and OTel batch exporters."
    },
    {
      "field": "Load Balancer",
      "detail": "ALB/Nginx/Envoy keep-alive idle timeout and deregistration delay."
    }
  ],
  "workflowSteps": [
    {
      "stepTitle": "Separate Liveness and Readiness Endpoints",
      "actions": [
        "Implement GET /healthz (liveness): fast, dependency-free 200 OK checking only process responsiveness.",
        "Implement GET /readyz (readiness): checks critical local state and shallow dependency pings (SELECT 1, Redis PING) with short timeouts (<= 1s), returning 503 when draining."
      ]
    },
    {
      "stepTitle": "Handle SIGTERM and Load Balancer Propagation Delay",
      "actions": [
        "On SIGTERM/SIGINT, immediately flip isDraining = true so /readyz returns 503 Service Unavailable.",
        "Wait a short pre-drain propagation window (or use Kubernetes lifecycle.preStop sleep 5s) so kube-proxy/ALB removes the endpoint before closing sockets."
      ]
    },
    {
      "stepTitle": "Drain In-Flight HTTP Requests and Workers",
      "actions": [
        "Call server.close() / httpServer.Shutdown(ctx) to stop accepting new connections while allowing active requests to finish.",
        "Pause background queue consumers and wait for active jobs to complete or checkpoint."
      ]
    },
    {
      "stepTitle": "Close Pools and Flush Telemetry in Order",
      "actions": [
        "After HTTP/workers drain, close DB pools, Redis connections, and flush OpenTelemetry span/metric processors.",
        "Enforce a hard timeout guard (for example, 25s when terminationGracePeriodSeconds is 30s) and exit with code 0 on clean drain or 1 on forced timeout."
      ]
    },
    {
      "stepTitle": "Align Server Keep-Alive Timeouts with Load Balancer",
      "actions": [
        "Set backend HTTP keepAliveTimeout slightly higher than the upstream ALB/Nginx idle timeout (for example, 65s vs 60s ALB) to prevent race-condition 502s.",
        "Set headersTimeout slightly above keepAliveTimeout (for example, 66s) and run a rolling-deploy load test to verify zero dropped connections."
      ]
    }
  ],
  "rules": [
    "Server keepAliveTimeout > Load Balancer idle_timeout (for example, ALB 60s -> App keepAliveTimeout 65s).",
    "NEVER check external third-party APIs or non-critical dependencies inside /healthz (liveness); doing so causes cascading pod restarts.",
    "Always register SIGTERM handling once (idempotent guard) so duplicate signals do not abort draining prematurely."
  ],
  "pitfalls": [
    "Putting a PostgreSQL check in the liveness probe, causing Kubernetes to kill and restart all pods during a brief DB failover.",
    "Closing the DB pool immediately on SIGTERM before in-flight HTTP requests finish, turning active requests into 500s.",
    "Leaving Node.js default 5s keepAliveTimeout behind a 60s AWS ALB, causing intermittent 502 Bad Gateway errors."
  ],
  "checklist": [
    "Distinct /healthz (liveness) and /readyz (readiness with draining state) endpoints.",
    "Ordered SIGTERM shutdown handler draining HTTP, workers, DB/Redis, and OTel.",
    "Aligned HTTP keepAliveTimeout exceeding upstream proxy idle timeout.",
    "Rolling-deploy load test confirming zero dropped requests / 502s."
  ]
}""")


def build_template() -> Dict[str, str]:
    """Create starter JSON keyed by every required field."""
    return {item["field"]: "" for item in SKILL_SPEC["inputsRequired"]}


def validate_payload(payload: Dict[str, Any]) -> Dict[str, Any]:
    """Validate input JSON against required fields."""
    missing: List[str] = []
    present: List[str] = []
    for item in SKILL_SPEC["inputsRequired"]:
        field = item["field"]
        val = payload.get(field)
        if val is None or (isinstance(val, str) and not val.strip()):
            missing.append(field)
        else:
            present.append(field)
    total = len(SKILL_SPEC["inputsRequired"])
    score = round((len(present) / total) * 100, 1) if total else 100.0
    return {
        "skill": SKILL_SPEC["slug"],
        "ready": len(missing) == 0,
        "readinessPercent": score,
        "presentFields": present,
        "missingFields": missing,
    }


def render_runbook(payload: Dict[str, Any]) -> str:
    """Render structured Markdown runbook from supplied inputs."""
    lines = [
        f"# Runbook: [{SKILL_SPEC['id']}] {SKILL_SPEC['title']}",
        f"- Category: {SKILL_SPEC['category']}",
        "",
        "## Provided Inputs",
    ]
    for item in SKILL_SPEC["inputsRequired"]:
        field = item["field"]
        lines.append(f"- **{field}**: {payload.get(field, '<missing>')}")
    lines.append("")
    lines.append("## Workflow Steps")
    for idx, step in enumerate(SKILL_SPEC["workflowSteps"], start=1):
        lines.append(f"{idx}. **{step['stepTitle']}**")
        for act in step["actions"]:
            lines.append(f"   - {act}")
    lines.append("")
    lines.append("## Checklist")
    for chk in SKILL_SPEC["checklist"]:
        lines.append(f"- [ ] {chk}")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=f"Runner for {SKILL_SPEC['slug']}")
    parser.add_argument("--info", action="store_true")
    parser.add_argument("--checklist", action="store_true")
    parser.add_argument("--template", metavar="FILE")
    parser.add_argument("--validate", metavar="FILE")
    parser.add_argument("--runbook", metavar="FILE")
    args = parser.parse_args()

    if args.template:
        out_path = Path(args.template)
        out_path.write_text(json.dumps(build_template(), indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print(f"Wrote starter input template to {out_path}")
        return 0
    if args.validate:
        data = json.loads(Path(args.validate).read_text(encoding="utf-8"))
        report = validate_payload(data)
        print(json.dumps(report, indent=2, ensure_ascii=False))
        return 0 if report["ready"] else 2
    if args.runbook:
        data = json.loads(Path(args.runbook).read_text(encoding="utf-8"))
        print(render_runbook(data))
        return 0
    if args.checklist:
        for idx, chk in enumerate(SKILL_SPEC["checklist"], start=1):
            print(f"{idx}. [ ] {chk}")
        return 0

    print(json.dumps({
        "id": SKILL_SPEC["id"],
        "slug": SKILL_SPEC["slug"],
        "title": SKILL_SPEC["title"],
        "category": SKILL_SPEC["category"],
        "requiredInputCount": len(SKILL_SPEC["inputsRequired"]),
        "workflowStepCount": len(SKILL_SPEC["workflowSteps"]),
    }, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
