# `langchainv.llms.llamav`

Capability-gated native local inference adapter compatible with
[`vlang-science/llama.v`](https://github.com/vlang-science/llama.v) (created
by [@james-yusuke](https://github.com/james-yusuke)) and local
GGUF HTTP endpoints, with zero mandatory VTL dependency in `langchainv/v.mod`.

## Modes & Capability Gates

- `.http` (default): calls `/v1/chat/completions` via an injectable
  `httputil.HTTPClient`, supporting buffered JSON and SSE streaming.
- `.cli`: invokes a validated `llama.v` executable with a validated `.gguf`
  model path (traversal and NUL bytes rejected; bounded prompt/output bytes).
- GPU backends (`.vulkan`, `.cuda`) are marked `hardware-unverified` and
  require explicit `allow_gpu_unverified: true` opt-in.
