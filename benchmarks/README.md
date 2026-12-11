# LangChainV Benchmarks

Offline `-prod` benchmarks for the LangChainV AI engineering runtime
(zero paid API calls, deterministic inputs, single-core pinned execution).

## Running Locally

From your `$VMODULES` parent directory under the mandatory 2 GiB memory scope:

```sh
flock /tmp/vlang_science_v.lock \
  systemd-run --user --scope --quiet -p MemoryMax=2G -p MemorySwapMax=0 -p CPUQuota=150% \
  /usr/bin/env VJOBS=1 VMODULES=/tmp/vlang-science-org-vmodules-m2:"$HOME/.vmodules" \
  v -no-parallel -cc gcc -prod -cflags -fno-lto -o /tmp/ai_slice_bench ./langchainv/benchmarks/ai_slice_bench.v
taskset -c 0 /tmp/ai_slice_bench
```
