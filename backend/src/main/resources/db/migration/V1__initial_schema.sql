-- K-Technics platform: initial schema (design document, "Data model" section)
-- PostgreSQL 16 + TimescaleDB

CREATE EXTENSION IF NOT EXISTS timescaledb;
CREATE EXTENSION IF NOT EXISTS pgcrypto; -- gen_random_uuid()

-- ---------------------------------------------------------------------------
-- Tenants
-- ---------------------------------------------------------------------------
CREATE TABLE tenants (
    id                   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name                 varchar(150) NOT NULL,
    slug                 varchar(60)  NOT NULL UNIQUE,          -- used in MQTT topics
    subscription_plan    varchar(30)  NOT NULL DEFAULT 'TRIAL',
    subscription_status  varchar(20)  NOT NULL DEFAULT 'TRIALING'
        CHECK (subscription_status IN ('TRIALING', 'ACTIVE', 'PAST_DUE', 'SUSPENDED')),
    current_period_end   date,
    max_devices          int          NOT NULL DEFAULT 3 CHECK (max_devices >= 0),
    is_active            boolean      NOT NULL DEFAULT true,
    created_at           timestamptz  NOT NULL DEFAULT now(),
    updated_at           timestamptz  NOT NULL DEFAULT now(),
    CHECK (slug ~ '^[a-z0-9][a-z0-9-]{1,58}[a-z0-9]$')
);

-- ---------------------------------------------------------------------------
-- Users (SUPER_ADMIN has no tenant; everyone else must have one)
-- ---------------------------------------------------------------------------
CREATE TABLE users (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id      uuid REFERENCES tenants(id) ON DELETE CASCADE,
    full_name      varchar(150) NOT NULL,
    email          varchar(255) NOT NULL UNIQUE,
    phone_number   varchar(20),                         -- E.164, e.g. +2547XXXXXXXX
    password_hash  text         NOT NULL,               -- BCrypt
    role           varchar(20)  NOT NULL
        CHECK (role IN ('SUPER_ADMIN', 'TENANT_ADMIN', 'OPERATOR', 'VIEWER')),
    is_active      boolean      NOT NULL DEFAULT true,
    last_login_at  timestamptz,
    created_at     timestamptz  NOT NULL DEFAULT now(),
    updated_at     timestamptz  NOT NULL DEFAULT now(),
    CHECK ((role = 'SUPER_ADMIN') = (tenant_id IS NULL))
);
CREATE INDEX idx_users_tenant ON users (tenant_id);

-- ---------------------------------------------------------------------------
-- Device profiles (tenant_id NULL = global template)
-- ---------------------------------------------------------------------------
CREATE TABLE device_profiles (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id         uuid REFERENCES tenants(id) ON DELETE CASCADE,
    name              varchar(100) NOT NULL,
    telemetry_schema  jsonb NOT NULL,   -- JSON Schema for telemetry payloads
    command_schema    jsonb NOT NULL,   -- JSON Schema for allowed commands
    created_at        timestamptz NOT NULL DEFAULT now(),
    updated_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_device_profiles_tenant ON device_profiles (tenant_id);

-- ---------------------------------------------------------------------------
-- Devices
-- ---------------------------------------------------------------------------
CREATE TABLE devices (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id           uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    profile_id          uuid NOT NULL REFERENCES device_profiles(id),
    hardware_uid        varchar(64)  NOT NULL UNIQUE,   -- e.g. ESP32 MAC / chip ID
    name                varchar(100) NOT NULL,
    mqtt_username       varchar(100) NOT NULL UNIQUE,   -- = device id as text
    mqtt_password_hash  text NOT NULL,                  -- BCrypt; plain shown once
    status              varchar(20)  NOT NULL DEFAULT 'PROVISIONED'
        CHECK (status IN ('PROVISIONED', 'ONLINE', 'OFFLINE', 'DISABLED')),
    firmware_version    varchar(30),
    last_seen_at        timestamptz,
    last_known_state    jsonb,
    created_at          timestamptz NOT NULL DEFAULT now(),
    updated_at          timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_devices_tenant ON devices (tenant_id);

-- ---------------------------------------------------------------------------
-- Telemetry (TimescaleDB hypertable)
-- ---------------------------------------------------------------------------
CREATE TABLE telemetry_logs (
    device_id    uuid NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    recorded_at  timestamptz NOT NULL,
    tenant_id    uuid NOT NULL,
    payload      jsonb NOT NULL,
    PRIMARY KEY (device_id, recorded_at)
);
SELECT create_hypertable('telemetry_logs', 'recorded_at', chunk_time_interval => interval '7 days');
CREATE INDEX idx_telemetry_tenant_time ON telemetry_logs (tenant_id, recorded_at DESC);

ALTER TABLE telemetry_logs SET (
    timescaledb.compress,
    timescaledb.compress_segmentby = 'device_id',
    timescaledb.compress_orderby = 'recorded_at DESC'
);
SELECT add_compression_policy('telemetry_logs', interval '7 days');
SELECT add_retention_policy('telemetry_logs', interval '90 days');
-- The hourly continuous aggregate (telemetry_hourly) comes in Phase 3:
-- it must run outside a transaction, so it gets its own migration.

-- ---------------------------------------------------------------------------
-- Commands sent to boards
-- ---------------------------------------------------------------------------
CREATE TABLE command_logs (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id         uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    device_id         uuid NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    issued_by         uuid REFERENCES users(id) ON DELETE SET NULL,  -- NULL = automation
    correlation_id    uuid NOT NULL UNIQUE,
    topic             varchar(255) NOT NULL,
    command_payload   jsonb NOT NULL,
    status            varchar(20) NOT NULL DEFAULT 'PENDING'
        CHECK (status IN ('PENDING', 'SENT', 'ACKED', 'FAILED', 'TIMEOUT')),
    response_payload  jsonb,
    sent_at           timestamptz,
    acked_at          timestamptz,
    created_at        timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_command_logs_device_time ON command_logs (device_id, created_at DESC);
CREATE INDEX idx_command_logs_tenant ON command_logs (tenant_id);

-- ---------------------------------------------------------------------------
-- Alert rules and events
-- ---------------------------------------------------------------------------
CREATE TABLE alert_rules (
    id                 uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id          uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    device_id          uuid REFERENCES devices(id) ON DELETE CASCADE,  -- NULL = all devices of profile_id
    profile_id         uuid REFERENCES device_profiles(id),
    name               varchar(100) NOT NULL,
    metric_key         varchar(60)  NOT NULL,
    operator           varchar(3)   NOT NULL CHECK (operator IN ('>', '>=', '<', '<=', '==', '!=')),
    threshold_value    numeric      NOT NULL,
    notify_sms         boolean NOT NULL DEFAULT true,
    notify_email       boolean NOT NULL DEFAULT false,
    cooldown_minutes   int     NOT NULL DEFAULT 15 CHECK (cooldown_minutes >= 0),
    is_enabled         boolean NOT NULL DEFAULT true,
    last_triggered_at  timestamptz,
    created_at         timestamptz NOT NULL DEFAULT now(),
    updated_at         timestamptz NOT NULL DEFAULT now(),
    CHECK (device_id IS NOT NULL OR profile_id IS NOT NULL)
);
CREATE INDEX idx_alert_rules_tenant ON alert_rules (tenant_id);
CREATE INDEX idx_alert_rules_device ON alert_rules (device_id);

CREATE TABLE alert_events (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id        uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    rule_id          uuid NOT NULL REFERENCES alert_rules(id) ON DELETE CASCADE,
    device_id        uuid NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
    observed_value   numeric NOT NULL,
    triggered_at     timestamptz NOT NULL DEFAULT now(),
    sms_status       varchar(20) CHECK (sms_status IN ('QUEUED', 'SENT', 'FAILED', 'SKIPPED')),
    email_status     varchar(20) CHECK (email_status IN ('QUEUED', 'SENT', 'FAILED', 'SKIPPED')),
    acknowledged_by  uuid REFERENCES users(id) ON DELETE SET NULL,
    acknowledged_at  timestamptz
);
CREATE INDEX idx_alert_events_tenant_time ON alert_events (tenant_id, triggered_at DESC);

-- ---------------------------------------------------------------------------
-- M-Pesa subscription payments
-- ---------------------------------------------------------------------------
CREATE TABLE subscription_payments (
    id                    uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id             uuid NOT NULL REFERENCES tenants(id) ON DELETE CASCADE,
    phone_number          varchar(20)   NOT NULL,
    amount                numeric(12,2) NOT NULL CHECK (amount > 0),
    merchant_request_id   varchar(100),
    checkout_request_id   varchar(100) UNIQUE,
    mpesa_receipt_number  varchar(30)  UNIQUE,     -- NULL until paid
    result_code           int,
    result_desc           text,
    billing_period_start  date NOT NULL,
    billing_period_end    date NOT NULL,
    status                varchar(20) NOT NULL DEFAULT 'PENDING'
        CHECK (status IN ('PENDING', 'PAID', 'FAILED', 'CANCELLED')),
    created_at            timestamptz NOT NULL DEFAULT now(),
    updated_at            timestamptz NOT NULL DEFAULT now(),
    CHECK (billing_period_end >= billing_period_start)
);
CREATE INDEX idx_subscription_payments_tenant ON subscription_payments (tenant_id, created_at DESC);
