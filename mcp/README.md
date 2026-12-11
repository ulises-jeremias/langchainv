# `langchainv.mcp.bridge`

Bridge between LangChainV `tools.Tool` / `schema.Document` contracts and V
`0.5.3`'s standard-library `vlib/mcp` client and server (`2025-11-25` and
`2026-07-28`), located at `mcp/bridge` (`import langchainv.mcp.bridge`) to avoid
short-name collision with `vlib/mcp`.

## Components

- `LangChainMCPServer`: wraps `mcp.Server`, registers `tools.Tool` handlers and
  `schema.Document` resources, and supports in-process HTTP handling.
- `MCPToolAdapter`: wraps an `mcp.Client` tool into `tools.Tool` for LangChainV
  agents.
- `InProcessHTTPTransport`: zero-socket `mcp.Transport` for deterministic
  offline integration testing.
