# `langchainv.evals`

Deterministic offline evaluation harness with exact-match, JSON Schema,
tool-call trajectory, and latency/token-budget graders.

## Capabilities

- `grade_exact_match`, `grade_json_schema`, `grade_trajectory`, `grade_budget`.
- `evaluate_suite`: executes deterministic `EvalTarget` functions over
  `EvalCase` suites and exports aggregate `EvalReport` JSON.
