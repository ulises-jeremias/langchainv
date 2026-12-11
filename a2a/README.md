# `langchainv.a2a`

Typed Agent-to-Agent (A2A) protocol contracts, HMAC-SHA256 signed task
envelopes, and deterministic in-process task routing.

## Capabilities

- `AgentCard` & `AgentSkill`: agent discovery metadata with validation.
- `TaskEnvelope`: JSON-RPC `2.0` task wrapper with `sign_envelope`,
  `verify_envelope`, `encode_envelope`, and `decode_envelope`.
- `TaskRouter`: offline in-process routing for multi-agent workflows.
