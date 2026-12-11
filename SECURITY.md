# Security policy

Do not publish API keys, tokens, private prompts, personal data, or provider
responses containing secrets in issues, pull requests, fixtures, logs, or
examples. Report suspected vulnerabilities privately through GitHub's Private
Vulnerability Reporting on `vlang-science/langchainv`.

Security-sensitive code includes HTTP transport, URL/document loaders, SQL
tools, shell or filesystem tools, prompt rendering, serialization, provider
error handling, credential storage, MCP bridges, A2A message envelopes, OTel
trace exporters, and prompt-guard / tool-argument sanitizers. Changes in these
areas must consider SSRF, path traversal, indirect prompt injection, tool-call
argument injection, unbounded resource use, secret leakage, and unsafe tool
execution.

Routine tests must use fake credentials and deterministic offline fixtures. A
test must not contact a billable provider unless it is explicitly opt-in.
