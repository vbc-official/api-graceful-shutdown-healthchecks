#!/usr/bin/env node
"use strict";

const fs = require("fs");
const path = require("path");

const SKILL_SPEC = {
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
};

function buildTemplate() {
  const tpl = {};
  for (const item of SKILL_SPEC.inputsRequired) {
    tpl[item.field] = "";
  }
  return tpl;
}

function validateInput(payload) {
  const present = [];
  const missing = [];
  for (const item of SKILL_SPEC.inputsRequired) {
    const val = payload[item.field];
    if (val === undefined || val === null || String(val).trim() === "") missing.push(item.field);
    else present.push(item.field);
  }
  const total = SKILL_SPEC.inputsRequired.length;
  const score = total > 0 ? Math.round((present.length / total) * 1000) / 10 : 100;
  return { slug: SKILL_SPEC.slug, ready: missing.length === 0, readinessPercent: score, presentFields: present, missingFields: missing };
}

function main() {
  const args = process.argv.slice(2);
  const tplIdx = args.indexOf("--template");
  if (tplIdx !== -1 && args[tplIdx + 1]) {
    const target = path.resolve(args[tplIdx + 1]);
    fs.writeFileSync(target, JSON.stringify(buildTemplate(), null, 2) + "\n", "utf8");
    console.log("Created template:", target);
    return;
  }
  const valIdx = args.indexOf("--validate");
  if (valIdx !== -1 && args[valIdx + 1]) {
    const result = validateInput(JSON.parse(fs.readFileSync(path.resolve(args[valIdx + 1]), "utf8")));
    console.log(JSON.stringify(result, null, 2));
    if (!result.ready) process.exitCode = 2;
    return;
  }
  if (args.includes("--checklist")) {
    SKILL_SPEC.checklist.forEach((item, i) => console.log(`${i + 1}. [ ] ${item}`));
    return;
  }
  console.log(JSON.stringify({
    id: SKILL_SPEC.id,
    slug: SKILL_SPEC.slug,
    title: SKILL_SPEC.title,
    category: SKILL_SPEC.category,
    requiredFields: SKILL_SPEC.inputsRequired.map((x) => x.field),
  }, null, 2));
}

if (require.main === module) {
  main();
}

module.exports = { SKILL_SPEC, buildTemplate, validateInput };
