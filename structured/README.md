# `langchainv.structured`

Typed JSON-Schema-enforced structured outputs with markdown-fence extraction,
trailing-comma repair, and bounded model retry loops.

## Capabilities

- `StructuredParser`: extracts JSON from fenced or prose-wrapped responses,
  optionally repairs trailing commas, validates instances against
  `jsonschema.Definition`, and decodes into typed V structs via `parse_typed[T]`.
- `generate_with_repair`: drives `llms.Model` with `json_mode: true` and
  appends exact schema validation errors across bounded retry attempts.
