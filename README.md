# K-Technics IoT Platform

Multi-tenant SaaS platform for connecting ESP32/STM32 circuit boards: live telemetry, remote commands, SMS/email alerts and M-Pesa subscription billing.

Full design: [K-Technics IoT Platform — Design Review and Technical Specification](https://claude.ai/artifact/U3ML4XGqMdarJ8azk6rrh2) (summary in [docs/DESIGN.md](docs/DESIGN.md)).

## Repository layout

| Folder | Contents |
| --- | --- |
| `backend/` | Spring Boot 3 / Java 21 API, MQTT bridge, Flyway migrations |
| `frontend/` | React + Vite + TypeScript dashboard and PWA (Phase 3) |
| `firmware/` | C++ firmware for ESP32 (PlatformIO) and STM32 notes (Phase 2) |
| `deploy/` | Docker Compose for PostgreSQL + TimescaleDB, Redis and EMQX |
| `docs/` | Design summary and decisions |

## Stack

- **Backend:** Spring Boot 3.5, Java 21, Spring Security (JWT), Spring Data JPA, Flyway, HiveMQ MQTT client
- **Broker:** EMQX 5.8 (MQTT over TLS on 8883, Postgres auth and ACLs)
- **Data:** PostgreSQL 16 + TimescaleDB, Redis 7
- **Frontend:** React + Vite + TypeScript, PWA
- **Integrations:** Safaricom Daraja (M-Pesa STK Push), Africa's Talking (SMS), SMTP

## Run locally

Requirements: Java 21, Maven 3.9+, Docker.

```bash
cp .env.example .env            # then fill in DB_PASSWORD, EMQX_DASHBOARD_PASSWORD, JWT_SECRET
docker compose -f deploy/docker-compose.yml --env-file .env up -d
cd backend
set -a; . ../.env; set +a       # load the same variables for Spring Boot
mvn spring-boot:run
```

Flyway creates the schema on first start. EMQX dashboard: http://localhost:18083 (user `admin`).

Run tests (needs Docker for Testcontainers):

```bash
cd backend && mvn test
```

## Build phases

1. **Foundations** — project setup, schema, JWT auth, tenants, users, cross-tenant tests ← *current*
2. **Devices and MQTT** — profiles, registration, EMQX auth/ACLs, ESP32 reference firmware
3. **Telemetry and live dashboard** — ingest pipeline, WebSocket, React dashboard
4. **Commands** — command API, ack/timeout tracking, firmware handlers
5. **Alerts** — rules, cooldown, Africa's Talking SMS, email
6. **Billing and super-admin** — Daraja STK Push, subscription states (14-day grace period)
7. **Hardening and pilot** — Row-Level Security, rate limits, backups, monitoring, VPS deploy

---

Powered by PalDevs · © 2026 Paul Kagombe
