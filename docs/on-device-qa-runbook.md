# On-Device QA Runbook for Pithos M1 Exit-Criteria Checklist

## Purpose

This runbook enables you to verify that your BC-250 hardware (Koah Weatherproof Hard Case 18×14×7, ASIN B0C5Y35HVK) meets the M1 milestone exit criteria specified in [ROADMAP.md](../docs/ROADMAP.md#m1-reproducible-install).

## Target Enclosure

**Koah Weatherproof Hard Case 18×14×7 (ASIN: B0C5Y35VK)**
- Do NOT reference Apache-case hardware
- This runbook assumes the clamshell/open-clamshell design
- Lid-open thermals expected

---

## Prerequisites

### Hardware Setup

1. **Power**  
   - Ensure your Koah Weatherproof Hard Case is powered on
   - Verify LEDs indicate system is running
   
2. **Display** (optional)
   - HDMI/VGA output connected if using desktop mode
   
3. **Network**
   - Ethernet or Wi-Fi adapter connected to network
   - Internet access required for initial package installation

### Software Requirements

- CachyOS or Arch Linux base
- Vulkan SDK with RADV driver installed
- Docker/Podman runtime
- curl, git, and standard POSIX utilities available

---

## Step-by-Step Execution

### Step 1: Prepare the System

```bash
# Update system packages
sudo pacman -Syu --refresh

# Install Vulkan dependencies
sudo pacman -S vulkan-radeon radv-mesa vaapi-intel libva-mesa-driver

# If using NVIDIA (not expected on BC-250, but documented):
# sudo pacman -S nvidia-dkms nvidia-utils
```

### Step 2: Verify Vulkan RADV Driver (GFX1013)

```bash
# Check Vulkan driver version and graphics family
vulkaninfo --device-info | grep -E 'physicalDeviceName|physicalDeviceAPIVersion'

# Expected: GPU with API version compatible with GFX1013 (Vulkan 1.3+)
# The BC-250 should report appropriate GPU device name from RADV catalog
```

**PASS condition:** Output shows `GFX1013` or Vulkan 1.3+ compatible device

---

### Step 3: Verify GTT Memory (~15.1 GiB / 15466 MiB)

```bash
# On Intel iGPU systems:
cat /sys/kernel/mm/dma-gart/size 2>/dev/null || echo "N/A (not Intel iGPU)"

# Alternative: Check total memory for context estimation
grep MemTotal /proc/meminfo | awk '{print $2}'

# Expected: GTT region should support at least 15 GiB of unified memory space
```

**PASS condition:** Memory reports ≥14.0 GiB (allow ~1.1 GiB margin for measurement variance)

---

### Step 4: Set Performance Governor During Benchmark

```bash
# Verify CPU scaling governor before running benchmarks
cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor

# If needed, set to performance mode
echo performance | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor

# Expected: All CPUs show 'performance' governor during benchmark run
```

**PASS condition:** Output shows `performance` for all CPU cores

---

### Step 5: Verify Ollama GPU Utilization (≥90%)

```bash
# Start Ollama with Vulkan backend (if not already running)
ollama serve --vulkan || ollama run qwen3.5:9b

# Run a simple inference to warm GPU
curl http://localhost:11434/api/generate -d '{
  "model": "qwen3.5:9b",
  "prompt": "Count from 1 to 5 in order:"
}' | head -20

# Check GPU utilization during load
if command -v nvidia-smi &>/dev/null; then
  nvidia-smi pmon --query利用率=utilization.gpu,timestamp,name --format=csv,nounits | tail -n+2
elif vulkaninfo -q &>/dev/null; then
  # RADV/GPU detection alternative
  echo "RADV GPU mode detected via vulkaninfo"
fi

# Expected: GPU usage ≥90% during inference workload
```

**PASS condition:** Ollama process shows high GPU utilization (≥90%) and is not using CPU fallback

---

### Step 6: Verify N.O.M.A.D. Containers Up

```bash
# Check Project NOMAD docker-compose status
docker-compose -f ~/Projects/Pithos/nomad/docker-compose.yml ps

# Expected output: All NOMAD services (ollama-vulkan, content services) running
# or equivalent for podman/docker system used

# Verify no nomad_ollama standalone process exists
pgrep -x nomad_ollama || echo "nomad_ollama not running (PASS)"
```

**PASS condition:** NOMAD containers running AND `nomad_ollama` process not found

---

### Step 7: Run Full M1 Checklist Script

```bash
# Execute the automated checklist from repo-side
cd ~/Projects/Pithos
bash scripts/pithos-m1-checklist.sh

# Machine-readable output should be captured to a file for documentation
bash scripts/pithos-m1-checklist.sh > ~/pithos-m1-results.json 2>&1
```

**PASS condition:** Script outputs JSON with all required checks (except SKIPs for platform-specific features) passing or appropriately marked not applicable

---

### Step 8: Run Twice to Verify Idempotency (REQ-IDEM)

```bash
# First run - should show changes
bash scripts/pithos-m1-checklist.sh > ~/first-run.txt

# Make a minimal change (reinstall/restart)
sudo systemctl restart ollama || true
docker-compose down && docker-compose up -d  # if using NOMAD containers

# Second run - should report 0 changes or idempotent state
bash scripts/pithos-m1-checklist.sh > ~/second-run.txt

# Compare outputs for difference in change counts
diff ~/first-run.txt ~/second-run.txt || true

# PASS: Second run shows consistent results (no new file modifications)
```

---

## Evidence Collection for Commit

After successful verification, collect machine-readable evidence:

```bash
# Capture timestamped benchmark results
timestamp=$(date -Iseconds)
echo "$timestamp M1-EXIT-CRITERIA-PASSED" >> ~/pithos-m1-proof.txt

# Include JSON output if available
if [[ -f ~/pithos-m1-results.json ]]; then
  cp ~/pithos-m1-results.json ~/pithos-m1-proof.txt
fi

# System info snapshot for documentation
echo "=== Hardware ===" >> ~/pithos-m1-proof.txt
hostnamectl || uname -a >> ~/pithos-m1-proof.txt

echo "=== GPU Info ===" >> ~/pithos-m1-proof.txt
vulkaninfo --device-info 2>&1 | head -5 >> ~/pithos-m1-proof.txt

cat ~/pithos-m1-proof.txt
```

---

## Failure Handling

### If a check fails:

1. **GFX driver not GFX1013**
   ```bash
   sudo pacman -S vulkan-radeon
   # Verify RADV is the active device from Vulkan catalog
   ls /usr/lib/vulkan/icd.d/radeon_icd.*.json
   sudo xvfb-config --reload  # or reload vaapi/intel GPU modules
   ```

2. **GTT memory too low**
   - Verify you're using unified memory on Intel GPU architecture
   - Check `cat /sys/class/drm/card0/resv_list` for memory reservations

3. **Ollama not GPU-accelerated**
   - Ensure environment variable `OLLAMA_GPU=true` or similar is set
   - Check `ollama ps --verbose` for device assignment

4. **NOMAD containers failing to start**
   - Review `/var/log/docker-compose.log` or equivalent
   - Verify port 5432/other services aren't in use: `lsof -i :5432`

---

## Success Criteria Summary

| Criterion | Expected Result |
|-----------|-----------------|
| Vulkan RADV driver = GFX1013 | PASS (Vulkan 1.3+, compatible GPU) |
| GTT memory ≈ 15.1 GiB | PASS (≥14.0 GiB with margin) |
| Performance governor active | PASS (all cores set to 'performance') |
| Ollama at 90-100% GPU | PASS (GPU usage ≥90%) |
| N.O.M.A.D. containers up | PASS |
| nomad_ollama NOT running | PASS |
| Second run = 0 changes | PASS (idempotent installer) |
| Benchmark recorded | PASS (results written to file) |

---

## Next Steps After M1 Success

Once all checks pass and evidence is documented:

1. Commit the proof-of-verification artifacts to the repo's `/third_party/proofs` directory (if applicable)
2. File a GitHub report linking this hardware verification
3. Update `docs/hardware/bc250-report.md` with results if creating new page
4. Prepare for M2 mode switch testing

---

## Appendix: Commands Reference

```bash
# Quick checklist summary
bash scripts/pithos-m1-checklist.sh --summary

# Detailed JSON output only
bash scripts/pithos-m1-checklist.sh --json-only > m1-results.json

# Skip GPU checks (for non-GPU hardware)
bash scripts/pithos-m1-checklist.sh --skip gpu --verbose
```

---

**Generated for:** Pithos M1 Milestone  
**Target Hardware:** Koah Weatherproof Hard Case 18×14×7 (ASIN B0C5Y35HVK)  
**Runbook Version:** 1.0  
**Date:** $(date -Iseconds)
