# LangChainV Benchmark Results (`v0.2.0`)

**Environment:** AMD Ryzen 9 5900X (`x86_64`, single-core pinned via `taskset -c 0`), `V 0.5.3` (`60dc762`), `gcc 16.2.1`, `-prod -cflags -fno-lto`, warm-up outside timing loops, 100% offline deterministic workloads.

| Benchmark | Workload | Elapsed (ms) | Throughput |
|---|---|---|---|
| Hybrid RRF Retrieval (`retrievers`) | 200 queries across 500 chunks (BM25 + dense cosine + RRF top-5) | `31.304` ms | `6,389` queries/sec |
| Prompt Guard + Redaction (`security`) | 2,000 injection scans + Bearer/API-key secret redactions | `15.484` ms | `129,165.6` ops/sec |
| Structured Repair + Schema (`structured`, `jsonschema`) | 1,000 fenced/trailing-comma JSON repairs + JSON Schema validations | `2.266` ms | `441,306.3` ops/sec |

Reproduce:

```sh
v -no-parallel -cc gcc -prod -cflags -fno-lto -o /tmp/lc_ai_bench ./langchainv/benchmarks/ai_slice_bench.v
taskset -c 0 /tmp/lc_ai_bench
```
