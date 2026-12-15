# tools

- `ollama-bench.sh`: measures prompt and generation speed for Ollama models. Needs `curl` and `jq`. Point it at a box with `OLLAMA_HOST=http://<ip>:11434`. Use `--loaded` to benchmark whatever is loaded, or pass model names. Post the results in a hardware report.
- `power-harness.sh`: power + Ollama throughput/TTFT measurement harness for the [#107](../docs/POWER-TUNING.md) power-tuning work. Subcommands `state` / `idle` / `bench` / `longrun`; needs `curl` and `jq`, no sudo. Point it at a box with `OLLAMA_HOST=http://<ip>:11434`; power source via `--power wall:URL` (wattmeter) / `hwmon` (amdgpu) / `powercap` (RAPL) / `none`. Protocol and tuning matrix: [docs/POWER-TUNING.md](../docs/POWER-TUNING.md).
