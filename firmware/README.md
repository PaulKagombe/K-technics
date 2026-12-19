# Firmware

C++ firmware for the boards. Starts in Phase 2.

- `esp32/` — reference firmware (PlatformIO, Arduino framework): Wi-Fi setup portal, MQTT over TLS, Last Will, telemetry, command handling with acks.
- STM32 boards connect through an ESP32 (ESP-AT) or a SIM7600-class modem that handles MQTT and TLS.

The firmware contract (topics, payloads, reconnect rules) is in [../docs/DESIGN.md](../docs/DESIGN.md) and the design document.
