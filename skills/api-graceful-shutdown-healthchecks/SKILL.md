---
name: api-graceful-shutdown-healthchecks
description: >-
  Use when: Eliminating 502 Bad Gateway and dropped-request errors during Kubernetes rolling updates, ECS deploys, or autoscaling scale-in. Implements zero-downtime deployment lifecycle handling with distinct liveness/readiness probes, SIGTERM connection draining, HTTP keep-alive coordination, and clean pool teardown. Produces: Distinct /healthz (liveness) and /readyz (readiness with draining state) endpoints. | Kích hoạt khi cần: Graceful Shutdown, Connection Draining và Liveness/Readiness Probes - Triển khai vòng đời deploy không downtime với liveness/readiness probes tách biệt, rút kết nối khi nhận SIGTERM, phối hợp HTTP keep-alive và đóng pool kết nối sạch sẽ..
---

# Graceful Shutdown, Connection Draining, and Liveness/Readiness Probes (Graceful Shutdown, Connection Draining và Liveness/Readiness Probes)

> **Language Rule / Quy tắc ngôn ngữ:** Respond in the user's language (English or Vietnamese) or bilingually when requested.
> **Category / Danh mục:** Backend & API Architecture | **Repository:** `vbc-official/api-graceful-shutdown-healthchecks`
> **VI Summary:** Triển khai vòng đời deploy không downtime với liveness/readiness probes tách biệt, rút kết nối khi nhận SIGTERM, phối hợp HTTP keep-alive và đóng pool kết nối sạch sẽ.

## 1. When to Use / Khi nào kích hoạt
- Eliminating 502 Bad Gateway and dropped-request errors during Kubernetes rolling updates, ECS deploys, or autoscaling scale-in.
- Separating /healthz (liveness) from /readyz (readiness) so transient DB blips do not trigger crash-loops.
- Ensuring workers and servers close DB pools, Redis, and telemetry exporters cleanly on exit.

## 2. Core Principles & Standards / Nguyên tắc & Tiêu chuẩn
- Liveness != Readiness: /healthz checks only if the process is alive (not deadlocked); /readyz checks if the pod can accept traffic.
- Drain before closing: on SIGTERM, immediately fail readiness (or stop accepting new connections) and wait for load balancer deregistration + in-flight requests.
- Bounded shutdown timeout: enforce a hard exit deadline slightly below Kubernetes terminationGracePeriodSeconds.

## 3. Required Inputs / Dữ liệu đầu vào
| Input Field | Requirement & Format |
| :--- | :--- |
| **Orchestrator** | Kubernetes (Pod lifecycle, preStop hook, terminationGracePeriodSeconds) or ECS/systemd. |
| **Runtime Stack** | Node.js (Fastify/Express), Python (Uvicorn/Gunicorn), or Go (http.Server.Shutdown). |
| **Dependencies** | PostgreSQL pool, Redis client, Kafka/queue consumers, and OTel batch exporters. |
| **Load Balancer** | ALB/Nginx/Envoy keep-alive idle timeout and deregistration delay. |

## 4. Step-by-Step Workflow / Quy trình thực hiện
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

## 5. Rules, Formulas & Guardrails / Quy tắc kiểm soát
- Server keepAliveTimeout > Load Balancer idle_timeout (for example, ALB 60s -> App keepAliveTimeout 65s).
- NEVER check external third-party APIs or non-critical dependencies inside /healthz (liveness); doing so causes cascading pod restarts.
- Always register SIGTERM handling once (idempotent guard) so duplicate signals do not abort draining prematurely.

## 6. Common Pitfalls & Verification Checklist / Lỗi thường gặp & Checklist nghiệm thu
### Common Pitfalls to Avoid
- [!] Putting a PostgreSQL check in the liveness probe, causing Kubernetes to kill and restart all pods during a brief DB failover.
- [!] Closing the DB pool immediately on SIGTERM before in-flight HTTP requests finish, turning active requests into 500s.
- [!] Leaving Node.js default 5s keepAliveTimeout behind a 60s AWS ALB, causing intermittent 502 Bad Gateway errors.

### Verification Checklist
- [ ] Distinct /healthz (liveness) and /readyz (readiness with draining state) endpoints.
- [ ] Ordered SIGTERM shutdown handler draining HTTP, workers, DB/Redis, and OTel.
- [ ] Aligned HTTP keepAliveTimeout exceeding upstream proxy idle timeout.
- [ ] Rolling-deploy load test confirming zero dropped requests / 502s.
