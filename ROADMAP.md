# LangChainV Roadmap

This roadmap tracks the evolution of `vlang-science/langchainv` as the AI
engineering framework of the Vlang Science ecosystem.

## Completed Milestones

### v0.1.0 — Core LangChainGo Parity & Bounded Provider Suite
- `schema`, `jsonschema`, `prompts`, `outputparser`, `chains`, `agents` (ReAct, conversational,
  tool-calling)
- `llms` (15 providers + in-memory/SQLite caches + middleware), `embeddings` (9 providers),
  `vectorstores` (13 backends)
- `memory` (buffer, token buffer, SQLite, PostgreSQL, Zep), `documentloaders`, `textsplitter`,
  `tools`, `httputil`, `testing/llmtest`

### v0.2.0 — Vlang Science Migration & AI Engineering Vertical Slice
- Migrated namespace from `ulises_jeremias.langchainv` to flat `langchainv`
  (`vlang-science/langchainv`) with MIT + `@ulises-jeremias` attribution
- Added `llms/llamav` (capability-gated GGUF / `llama.v` adapter), `llms/streaming.v`
  (SSE/NDJSON + backpressure)
- Added `structured` (JSON Schema validation + retry/repair), `agents/stateful.v`
  (SQLite/in-memory checkpoints + SHA-256 integrity + idempotent resume)
- Added `retrievers/hybrid.v` (BM25 + dense cosine RRF + provenance), `mcp/bridge`
  (`vlib/mcp`), `a2a` (HMAC-signed envelopes), `telemetry/otel.v` (redacted OTLP/JSON),
  `evals`, and `security/prompt_guard.v`

## Upcoming Milestones

### v0.3.0 — Ecosystem Integrations & Multimodal Workflows
- Optional `vdl` vector-column and Arrow/Parquet ingestion bridge (isolated behind adapter
  boundary without adding mandatory `v.mod` dependencies)
- Enhanced `science-mcp` skill/tool orchestration recipes and studio trace visualization exports
- Expanded multi-turn `evals` regression suites and streaming tool-call accumulation across all
  chat providers
