# LangChainV Architecture

`vlang-science/langchainv` is a zero-external-dependency (`dependencies: []` in
`v.mod`) composable LLM and AI engineering framework written in V `0.5.3`.

## Package Layering & Dependency Boundaries

```text
  examples/* , benchmarks/*
            │
            ▼
  agents · chains · structured · evals · mcp/bridge · a2a · telemetry
            │
            ▼
  llms (providers, llamav, streaming, cache) · retrievers · vectorstores · tools · memory · prompts · outputparser
            │
            ▼
  schema · jsonschema · security · callbacks · httputil · embeddings · textsplitter · documentloaders
            │
            ▼
  V 0.5.3 Stdlib (net.http, x.json2, mcp, db.sqlite, crypto.*, sync, context)
```

## Core Architectural Invariants

1. **Zero Mandatory External Dependencies (`v.mod` `dependencies: []`):**
   Core packages compile using only the V standard library. Optional external
   ecosystems (`llama.v` / `vtl` / `vdl`) stay isolated behind capability-gated
   adapters (`llms/llamav`) without polluting core `v.mod` dependencies.
2. **Bounded I/O & Admission Controls:**
   Every HTTP client (`httputil`), streaming parser (`llms/streaming.v`),
   JSON Schema validator (`jsonschema`), checkpoint store (`agents/stateful.v`),
   and prompt guard (`security/prompt_guard.v`) enforces explicit byte, depth,
   iteration, or buffer bounds.
3. **Offline-First Testability:**
   All model, embedding, vector-store, MCP, and A2A contracts accept injectable
   fakes or in-process transports so CI exercises 100% of packages without live
   credentials or billable API calls.
4. **Security by Default:**
   `security/prompt_guard.v` provides nonce-tagged untrusted-data isolation,
   indirect prompt-injection detection, recursive JSON/array/case-insensitive
   tool-call path sanitization, and multi-block PEM/token secret redaction
   integrated into `telemetry/otel.v` and `agents/tool_calling.v`.
