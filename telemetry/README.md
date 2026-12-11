# `langchainv.telemetry`

OpenTelemetry-compatible OTLP/JSON span/trace exporter with automatic secret
redaction and a `callbacks.Handler` adapter.

## Capabilities

- `Tracer`: bounded thread-safe span collection and `export_otlp_json()`
  producing OTLP `resourceSpans` JSON.
- Secret redaction: automatically masks secret-named attribute keys
  (`api_key`, `authorization`, `token`, `secret`, `password`) and applies
  `security.redact_secrets` to values, events, and error messages.
- `OTelCallbackHandler`: implements `callbacks.Handler` for zero-friction
  tracing across LLMs, chains, agents, tools, and retrievers.
