# ADR-001: LangChainV Flat Namespace, Zero-Core-Dependency Boundary, and AI Engineering Slice

- **Status:** Accepted
- **Date:** 2026-12-11
- **Repository:** `vlang-science/langchainv`

## Context

LangChainV originated under `ulises_jeremias.langchainv` (`v0.1.0`) and was
transferred to the `vlang-science` organization as a foundational AI
engineering library. In V `0.5.3`, dotted `v.mod` names force nested
`$VMODULES/<org>/<pkg>` install layouts and create coupling across VPM and
sibling `vlang-science/*` modules (`science-mcp`, `vdl`, `studio`). Furthermore,
`vlib/mcp` shares the short module name `mcp`, causing a compiler collision if a
sibling module declaring `module mcp` attempts to import `vlib/mcp`.

## Decision

1. **Flat Canonical Namespace:** Migrate `v.mod` `name` to `'langchainv'`,
   `version` to `'0.2.0'`, and all internal imports to `langchainv.*`,
   preserving MIT attribution to `@ulises-jeremias`.
2. **Zero Mandatory Core Dependencies:** Keep `dependencies: []` in
   `langchainv/v.mod`. Native local inference (`llms/llamav`) uses HTTP/CLI
   capability gates (`hardware-unverified` GPU opt-in) rather than coupling core
   LangChainV to `vtl` or C toolchains.
3. **`mcp/bridge` Submodule Isolation:** Host the `vlib/mcp` bridge at
   `langchainv/mcp/bridge` (`module bridge`, `import langchainv.mcp.bridge`) so
   `import mcp` resolves unambiguously to `vlib/mcp`.
4. **Security & Governance Floor:** Enforce DangerJS linked-issue checks,
   `missing_public_docs=0`, recursive tool-call path/arg sanitization, and
   multi-block secret redaction in telemetry and prompt guards.

## Consequences

- Downstream consumers import `langchainv.*` cleanly after installing from
  `https://github.com/vlang-science/langchainv`.
- CI runs offline across all 78 test packages and 12 examples without external
  dependencies or paid API keys.
