---
layout: default
title: Component map
permalink: /components/
---

# Component map

Use this map to find the package guide. Package READMEs describe constructors, supported options, resource limits, and known gaps.

Browse the [provider and backend catalog](../providers/) to find adapter guides by integration name.

| Area | Packages | Purpose |
|---|---|---|
| Contracts and schemas | [`schema`](https://github.com/vlang-science/langchainv/blob/main/schema/README.md), [`jsonschema`](https://github.com/vlang-science/langchainv/blob/main/jsonschema/README.md), [`structured`](https://github.com/vlang-science/langchainv/blob/main/structured/README.md) | Shared documents/messages, bounded JSON schema validation, and retry/repair structured outputs. |
| Model calls | [`llms`](https://github.com/vlang-science/langchainv/blob/main/llms/README.md) and provider guides | Common model contracts, SSE/NDJSON streaming backpressure, and isolated provider + `llama.v` adapters. |
| Embeddings | [`embeddings`](https://github.com/vlang-science/langchainv/tree/main/embeddings) and provider guides | Vectorization, batching, and vector math. |
| Prompts and parsing | [`prompts`](https://github.com/vlang-science/langchainv/blob/main/prompts/README.md), [`outputparser`](https://github.com/vlang-science/langchainv/blob/main/outputparser/README.md) | Prompt construction and typed response parsing. |
| Composition & interop | [`chains`](https://github.com/vlang-science/langchainv/blob/main/chains/README.md), [`agents`](https://github.com/vlang-science/langchainv/blob/main/agents/README.md), [`mcp`](https://github.com/vlang-science/langchainv/blob/main/mcp/README.md), [`a2a`](https://github.com/vlang-science/langchainv/blob/main/a2a/README.md) | Multi-step calls, strict/stateful checkpointed agents, `vlib/mcp` bridge, and signed A2A task envelopes. |
| State | [`memory`](https://github.com/vlang-science/langchainv/blob/main/memory/README.md) | Conversation history and bounded buffers. |
| Tools | [`tools`](https://github.com/vlang-science/langchainv/tree/main/tools) | Search, SQL, and external tool adapters. |
| Retrieval | [`textsplitter`](https://github.com/vlang-science/langchainv/blob/main/textsplitter/README.md), [`vectorstores`](https://github.com/vlang-science/langchainv/tree/main/vectorstores), [`retrievers`](https://github.com/vlang-science/langchainv/blob/main/retrievers/README.md) | Document chunking, vector stores, and hybrid BM25+dense RRF retrieval with provenance. |
| Input and transport | [`documentloaders`](https://github.com/vlang-science/langchainv/blob/main/documentloaders/README.md), [`httputil`](https://github.com/vlang-science/langchainv/blob/main/httputil/README.md) | Bounded file loading and HTTP transport behavior. |
| Observability, evals & safety | [`callbacks`](https://github.com/vlang-science/langchainv/blob/main/callbacks/README.md), [`telemetry`](https://github.com/vlang-science/langchainv/blob/main/telemetry/README.md), [`evals`](https://github.com/vlang-science/langchainv/blob/main/evals/README.md), [`security`](https://github.com/vlang-science/langchainv/blob/main/security/README.md), [`testing/llmtest`](https://github.com/vlang-science/langchainv/tree/main/testing/llmtest) | Lifecycle events, redacted OTLP telemetry, deterministic evals, prompt-guard sanitization, and opt-in model checks. |

## Provider and backend catalog

- [LLM providers](https://github.com/vlang-science/langchainv/tree/main/llms) · [Embedding providers](https://github.com/vlang-science/langchainv/tree/main/embeddings) · [Vector stores](https://github.com/vlang-science/langchainv/tree/main/vectorstores)
- [Complete API and parity status](../reference/)
