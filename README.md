# Graceful Shutdown, Connection Draining, and Liveness/Readiness Probes (Graceful Shutdown, Connection Draining và Liveness/Readiness Probes)

> **Category / Danh mục:** Backend & API Architecture | **Repository:** `vbc-official/api-graceful-shutdown-healthchecks` | **License:** MIT

- **EN:** Implements zero-downtime deployment lifecycle handling with distinct liveness/readiness probes, SIGTERM connection draining, HTTP keep-alive coordination, and clean pool teardown.
- **VI:** **Graceful Shutdown, Connection Draining và Liveness/Readiness Probes** - Triển khai vòng đời deploy không downtime với liveness/readiness probes tách biệt, rút kết nối khi nhận SIGTERM, phối hợp HTTP keep-alive và đóng pool kết nối sạch sẽ.

---

## 1. Overview & Core Capabilities / Tổng quan & Chức năng

This bilingual SEO skill equips AI agents and practitioners with a complete, repeatable execution workflow for **Graceful Shutdown, Connection Draining, and Liveness/Readiness Probes** (**Graceful Shutdown, Connection Draining và Liveness/Readiness Probes**):
1. **Input Schema Enforcement / Kiểm tra đầu vào:** Validates 4 required input fields before execution begins.
2. **Structured 5-Step Workflow / Quy trình 5 bước chuẩn:** Guides execution from discovery and standards checks through final deliverable generation.
3. **Guardrails & Quality Gate / Kiểm soát chất lượng:** Enforces domain rules, highlights common failure modes, and provides a 4-item verification checklist.

## 2. When to Use & Sample Prompts / Khi nào sử dụng & Câu lệnh mẫu

- Eliminating 502 Bad Gateway and dropped-request errors during Kubernetes rolling updates, ECS deploys, or autoscaling scale-in.
- Separating /healthz (liveness) from /readyz (readiness) so transient DB blips do not trigger crash-loops.
- Ensuring workers and servers close DB pools, Redis, and telemetry exporters cleanly on exit.

**Sample Prompts (EN / VI):**
- *"Use `api-graceful-shutdown-healthchecks` to execute Graceful Shutdown, Connection Draining, and Liveness/Readiness Probes for my current project."*
- *"Áp dụng skill `api-graceful-shutdown-healthchecks` (Graceful Shutdown, Connection Draining và Liveness/Readiness Probes) cho dự án hiện tại và xuất checklist nghiệm thu."*
- *"Generate the required input template and verification checklist for Graceful Shutdown, Connection Draining, and Liveness/Readiness Probes."*

## 3. Core Principles & Standards / Nguyên tắc & Tiêu chuẩn

- Liveness != Readiness: /healthz checks only if the process is alive (not deadlocked); /readyz checks if the pod can accept traffic.
- Drain before closing: on SIGTERM, immediately fail readiness (or stop accepting new connections) and wait for load balancer deregistration + in-flight requests.
- Bounded shutdown timeout: enforce a hard exit deadline slightly below Kubernetes terminationGracePeriodSeconds.

## 4. Required Inputs / Dữ liệu đầu vào

| Input Field | Requirement & Format |
| :--- | :--- |
| **Orchestrator** | Kubernetes (Pod lifecycle, preStop hook, terminationGracePeriodSeconds) or ECS/systemd. |
| **Runtime Stack** | Node.js (Fastify/Express), Python (Uvicorn/Gunicorn), or Go (http.Server.Shutdown). |
| **Dependencies** | PostgreSQL pool, Redis client, Kafka/queue consumers, and OTel batch exporters. |
| **Load Balancer** | ALB/Nginx/Envoy keep-alive idle timeout and deregistration delay. |

**Sample JSON Payload (`input.json`):**
```json
{
  "Orchestrator": "<Kubernetes (Pod lifecycle, preStop hook, termina>",
  "Runtime Stack": "<Node.js (Fastify/Express), Python (Uvicorn/Gunic>",
  "Dependencies": "<PostgreSQL pool, Redis client, Kafka/queue consu>",
  "Load Balancer": "<ALB/Nginx/Envoy keep-alive idle timeout and dere>"
}
```

## 5. Step-by-Step Workflow / Quy trình thực hiện từng bước

### Step 1: Separate Liveness and Readiness Endpoints
  - Implement GET /healthz (liveness): fast, dependency-free 200 OK checking only process responsiveness.
  - Implement GET /readyz (readiness): checks critical local state and shallow dependency pings (SELECT 1, Redis PING) with short timeouts (<= 1s), returning 503 when draining.

### Step 2: Handle SIGTERM and Load Balancer Propagation Delay
  - On SIGTERM/SIGINT, immediately flip isDraining = true so /readyz returns 503 Service Unavailable.
  - Wait a short pre-drain propagation window (or use Kubernetes lifecycle.preStop sleep 5s) so kube-proxy/ALB removes the endpoint before closing sockets.

### Step 3: Drain In-Flight HTTP Requests and Workers
  - Call server.close() / httpServer.Shutdown(ctx) to stop accepting new connections while allowing active requests to finish.
  - Pause background queue consumers and wait for active jobs to complete or checkpoint.

### Step 4: Close Pools and Flush Telemetry in Order
  - After HTTP/workers drain, close DB pools, Redis connections, and flush OpenTelemetry span/metric processors.
  - Enforce a hard timeout guard (for example, 25s when terminationGracePeriodSeconds is 30s) and exit with code 0 on clean drain or 1 on forced timeout.

### Step 5: Align Server Keep-Alive Timeouts with Load Balancer
  - Set backend HTTP keepAliveTimeout slightly higher than the upstream ALB/Nginx idle timeout (for example, 65s vs 60s ALB) to prevent race-condition 502s.
  - Set headersTimeout slightly above keepAliveTimeout (for example, 66s) and run a rolling-deploy load test to verify zero dropped connections.

## 6. Rules, Formulas & Guardrails / Quy tắc & Định mức kiểm soát

- Server keepAliveTimeout > Load Balancer idle_timeout (for example, ALB 60s -> App keepAliveTimeout 65s).
- NEVER check external third-party APIs or non-critical dependencies inside /healthz (liveness); doing so causes cascading pod restarts.
- Always register SIGTERM handling once (idempotent guard) so duplicate signals do not abort draining prematurely.

## 7. Common Pitfalls & Verification Checklist / Lỗi thường gặp & Checklist nghiệm thu

### Common Pitfalls to Avoid
- [!] Putting a PostgreSQL check in the liveness probe, causing Kubernetes to kill and restart all pods during a brief DB failover.
- [!] Closing the DB pool immediately on SIGTERM before in-flight HTTP requests finish, turning active requests into 500s.
- [!] Leaving Node.js default 5s keepAliveTimeout behind a 60s AWS ALB, causing intermittent 502 Bad Gateway errors.

### Verification Checklist
- [ ] Distinct /healthz (liveness) and /readyz (readiness with draining state) endpoints.
- [ ] Ordered SIGTERM shutdown handler draining HTTP, workers, DB/Redis, and OTel.
- [ ] Aligned HTTP keepAliveTimeout exceeding upstream proxy idle timeout.
- [ ] Rolling-deploy load test confirming zero dropped requests / 502s.

## 8. Installation & Repository Layout / Hướng dẫn Cài đặt & Cấu trúc Kho

### Quick Install / Cài đặt nhanh
```bash
git clone https://github.com/vbc-official/api-graceful-shutdown-healthchecks.git
```

- **Antigravity Plugin:** Copy this repository into `%USERPROFILE%\.gemini\config\plugins\api-graceful-shutdown-healthchecks` (Windows) or `~/.gemini/config/plugins/api-graceful-shutdown-healthchecks` (macOS/Linux).
- **Standalone Skill (Antigravity / Claude Code / Codex / Cursor / Gemini CLI):** Copy `skills/api-graceful-shutdown-healthchecks/` into `.agents/skills/api-graceful-shutdown-healthchecks` or `.claude/skills/api-graceful-shutdown-healthchecks`.

### Repository Layout / Cấu trúc tệp
```text
api-graceful-shutdown-healthchecks/
├── SKILL.md                              # Bilingual EN/VI agent instruction specification
├── skills/api-graceful-shutdown-healthchecks/SKILL.md         # Plugin-compatible skill path
├── plugin.json                           # Antigravity plugin manifest
├── README.md                             # Bilingual EN/VI user & SEO guide
└── assets/icon.svg
```

## License / Giấy phép

MIT License - Copyright (c) 2026 Vietnam Enterprise Community Development Co., Ltd. (VBC).
