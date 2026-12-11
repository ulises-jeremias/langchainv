# `langchainv.security`

Untrusted-content isolation, indirect prompt-injection detection, tool-call
argument/path sanitization, and deterministic secret redaction.

## Capabilities

- `wrap_untrusted_content`: isolates external documents inside nonce-tagged
  `<untrusted_data>` delimiters while escaping embedded closing tags.
- `detect_prompt_injection`: scores instruction override, system-prompt
  exfiltration, delimiter breakout, and coerced tool-abuse patterns.
- `sanitize_tool_call`: enforces tool allowlists, JSON object validation,
  path-traversal blocking, allowed directory prefix checks, and shell
  metacharacter rejection.
- `redact_secrets`: masks Bearer tokens, provider API keys, and PEM private-key
  blocks before telemetry export or logging.
