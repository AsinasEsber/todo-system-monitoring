# TODO system — lecture demo application

Application baseline from [StraysWonderland/hse-26-winter](https://github.com/StraysWonderland/hse-26-winter), extracted from its `todo-system/` directory. Monitoring changes are maintained separately in this project.

A small but real distributed system used as the running example across the course
(containers → Kubernetes → CI/CD → resilience → observability) and as the base for student projects.

![TODO system application and Kubernetes infrastructure](https://raw.githubusercontent.com/StraysWonderland/hse-26-winter/main/docs/diagrams/todo-system-kubernetes.svg)

```
browser ──► frontend (nginx + React) ──► todo-service ──► Postgres (db: todo)
                    │                         │
                    │                         └─ publishes CloudEvents ──► NATS ──► activity-service ──► Postgres (db: activity)
                    └──────────────────────────────────────────────────────────────────────┘ (reads feed)
```

| Component | Tech | Purpose in the course |
|---|---|---|
| `services/frontend` | React 19 + Vite, served by unprivileged nginx | static build, reverse proxy, runtime config via env |
| `services/todo-service` | Spring Boot 4.1, Java 21, Gradle (Kotlin DSL), JPA, Flyway | REST API, stateless, scalable, fault injection |
| `services/activity-service` | Spring Boot 4.1, NATS queue-group consumer | async messaging, idempotent consumer, competing consumers |
| Postgres 17 | one server, one database per service | state, volumes, StatefulSet later |
| NATS 2.11 (core) | pub/sub | event-driven communication |

Details: [architecture notes](https://github.com/StraysWonderland/hse-26-winter/blob/main/docs/architecture.md). Student projects: [project ideas](https://github.com/StraysWonderland/hse-26-winter/blob/main/docs/student-projects.md).

## Quick start

Requires Docker with the Compose v2 and buildx plugins (BuildKit). No local JDK or Node needed.

```bash
docker compose up -d --build --wait
open http://localhost:8080      # UI
open http://localhost:8222      # NATS monitoring
```

Find a service's ephemeral host port: `docker compose port todo-service 8080`.

**Colima / plain Docker CLI on macOS**

- `brew install docker docker-compose docker-buildx colima`, register the plugins
  (`"cliPluginsExtraDirs": ["/opt/homebrew/lib/docker/cli-plugins"]` in `~/.docker/config.json`).
- Give the VM enough memory: `colima start --cpu 4 --memory 8`. The default (2 GiB) is too small for
  parallel Gradle builds plus two JVMs; builds then die with exit 137.
- Keep the repo under `$HOME`: Colima only mounts the home directory into the VM, and Compose bind-mounts `infra/`.

## Local monitoring

See [local monitoring](monitoring/README.md) for the Prometheus/Grafana Compose
setup and the provisioned dashboard. Kubernetes and Helm deployment remains
required for the course project.

## Maintainer: generated files

`./scripts/bootstrap.sh` regenerates the Gradle wrappers and `package-lock.json` (in containers). Run it after
changing Gradle or npm dependencies and commit the result. Students never need it.

## API

| Method | Path | Notes |
|---|---|---|
| GET | `/api/todos` | newest first |
| POST | `/api/todos` | `{"title": "..."}` → 201 |
| GET / PATCH / DELETE | `/api/todos/{id}` | PATCH: `{"title"?, "done"?}` |
| GET | `/api/activity` | latest 50 events |
| GET | `/actuator/health/{liveness,readiness}`, `/actuator/prometheus` | per service, not routed via nginx |

Every API response carries `X-Served-By` (container/pod name) and `X-App-Version`.

## Configuration (env vars)

| Variable | Service | Default |
|---|---|---|
| `DB_URL`, `DB_USER`, `DB_PASSWORD` | todo, activity | localhost Postgres |
| `NATS_URL` | todo, activity | `nats://localhost:4222` |
| `APP_VERSION` | all | `dev` (build arg + env) |
| `PORT` | todo, activity | 8081 / 8082 locally, 8080 in containers |
| `CHAOS_FAILURE_RATE` (0–1), `CHAOS_LATENCY_MS` | todo | 0 |
| `SPRING_PROFILES_ACTIVE=json` | todo, activity | plain logs; `json` = ECS structured logs |
| `TODO_SERVICE_URL`, `ACTIVITY_SERVICE_URL` | frontend | compose service names |
| `NGINX_RESOLVER` | frontend | first `nameserver` in `/etc/resolv.conf` (Docker: `127.0.0.11`, Kubernetes: cluster DNS) |

## Inner loop (no image builds)

Needs a local JDK 21+ and Node 24 (`npm ci` once in `services/frontend`).

```bash
docker compose up -d --wait postgres nats
(cd services/todo-service && ./gradlew bootRun)       # :8081
(cd services/activity-service && ./gradlew bootRun)   # :8082
(cd services/frontend && npm run dev)                 # :5173, proxies /api to 8081/8082
```

## Kubernetes deployment

The Helm chart in `helm/todo-system/` is the only Kubernetes deployment definition. Environment-specific values
live in `helm/environments/`. After preparing a cluster and making the images available to it:

```bash
helm upgrade --install todo-system ./helm/todo-system \
  --namespace todo --create-namespace -f ./helm/environments/kind.yaml --wait
helm test todo-system --namespace todo
```

Chart details and values: [helm/todo-system/README.md](helm/todo-system/README.md).

NATS is the internal event bus: todo-service publishes task changes and activity-service consumes them to build
the activity feed. Postgres and NATS are third-party runtime dependencies; the chart can replace both with
existing services (`postgres.enabled=false`, `nats.enabled=false`).

## Demos

- [scripts/04-containers](scripts/04-containers/README.md) — lecture 04 Containers: images, networks, volumes and Compose
- [scripts/07-kubernetes](scripts/07-kubernetes/README.md) — lecture 07 Kubernetes: Pods, Deployments, Services, configuration, persistent state, Helm releases, scaling, rollouts and rollbacks

## Status and known gaps

Written without network access: **nothing here has been built or run yet.** Before the first lecture:

1. `./scripts/bootstrap.sh`, commit, then `docker compose up --build --wait`, then `AUTO=1` through each demo script.
2. Verify these assumptions (most likely failure points first):
   - Spring Boot **4.1.1** Gradle plugin with Gradle 9.4 and `io.spring.dependency-management` 1.1.7.
   - Boot 4 auto-configures a Jackson 3 `tools.jackson.databind.json.JsonMapper` bean (injected in both services).
   - `io.nats:jnats:2.20.5` exists and has `Nats.connectReconnectOnConnect(Options)` (activity-service) and `Nats.connect(Options)`; bump if a newer version is current.
   - todo-service starts without NATS (`NatsClient`, background connect); activity-service still blocks until NATS is reachable.
   - The nginx image entrypoint sources `/docker-entrypoint.d/10-resolver.envsh` before rendering templates, so `NGINX_RESOLVER` defaults to the container's DNS server (Compose and Kubernetes).
   - Helm chart: Postgres starts as uid 70 with `PGDATA` in a subdirectory (non-root, works on volumes with `lost+found`).
   - Helm 4 flags used by the 07 demo: `--take-ownership`, `--rollback-on-failure`, `uninstall --ignore-not-found`.
   - `/actuator/prometheus` is exposed with `spring-boot-starter-actuator` + `micrometer-registry-prometheus` under Boot 4 modularisation.
   - Image tags: `nginx:1.30-alpine` (made unprivileged in the Dockerfile), `nats:2.11-alpine`, `registry:3`, `node:24-alpine`.
3. Pin base images by digest once verified (see demo 20: tags move).
