# Design summary

The full specification lives in the shared document:
[K-Technics IoT Platform — Design Review and Technical Specification](https://claude.ai/artifact/U3ML4XGqMdarJ8azk6rrh2).
This file records the decisions so they travel with the code.

## Decisions (confirmed 2026-12-19)

| Topic | Decision |
| --- | --- |
| Backend | Spring Boot 3, Java 21, modular monolith |
| Frontend | React + Vite + TypeScript, installable PWA |
| Broker | EMQX 5.8, Postgres authentication and ACLs |
| Protocol | MQTT over TLS (8883); CoAP possible later via EMQX gateway for battery sensors |
| Firmware | C++ (Arduino framework via PlatformIO first, ESP-IDF later); STM32 uses an ESP32/modem for networking |
| Device profiles | Both global templates and tenant-made profiles |
| Telemetry retention | 90 days raw, 2 years hourly aggregate |
| Grace period | 14 days in `PAST_DUE` before suspension |
| Hosting | Docker Compose on one VPS |

## MQTT topics

`{tenant}` = tenant slug, `{device}` = device UUID.

| Topic | Direction | QoS | Retained |
| --- | --- | --- | --- |
| `ktechnics/{tenant}/{device}/telemetry` | board → cloud | 0 | no |
| `ktechnics/{tenant}/{device}/state` | board → cloud | 1 | yes |
| `ktechnics/{tenant}/{device}/status` | board → cloud | 1 | yes (Last Will `offline`) |
| `ktechnics/{tenant}/{device}/command` | cloud → board | 1 | no |
| `ktechnics/{tenant}/{device}/command/ack` | board → cloud | 1 | no |

## Schema

See `backend/src/main/resources/db/migration/V1__initial_schema.sql`.
