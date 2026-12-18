#!/usr/bin/env bash
set -euo pipefail

# Pruebas de estrés para cada métrica monitorizada en sevilla (2 vCPU, ~2 GB RAM, 10 GB disco)
# Uso: ./estres_sevilla.sh [cpu|ram|disco|red|todo]

TMP_DISK="/tmp/test_disco_sevilla.bin"
cleanup() { rm -f "$TMP_DISK"; }
trap cleanup EXIT INT TERM

stress_cpu() {
  echo "[sevilla] Estresando 2 vCPU al 100% durante 75s (alerta CPU Alta > 85%)..."
  timeout 75 sha256sum /dev/zero >/dev/null &
  timeout 75 sha256sum /dev/zero >/dev/null &
  wait
}

stress_ram() {
  echo "[sevilla] Reservando ~88% de RAM durante 60s (alerta RAM Alta > 85%)..."
  python3 - <<'PY'
import time
meminfo = {}
with open("/proc/meminfo") as f:
    for line in f:
        k, v = line.split(":", 1)
        meminfo[k] = int(v.strip().split()[0]) * 1024
target_bytes = int(meminfo["MemTotal"] * 0.88)
used_est = meminfo["MemTotal"] - meminfo.get("MemAvailable", meminfo["MemFree"])
alloc_bytes = max(64 * 1024 * 1024, target_bytes - used_est)
print(f"Reservando {alloc_bytes // (1024*1024)} MiB durante 60s...")
buf = bytearray(alloc_bytes)
for i in range(0, len(buf), 4096):
    buf[i] = 1
time.sleep(60)
del buf
PY
}

stress_disco() {
  echo "[sevilla] Llenando disco raíz hasta ~88% durante 60s (alerta Disco Lleno > 85%)..."
  read -r total_kb avail_kb < <(df -k --output=size,avail / | tail -n 1)
  used_kb=$((total_kb - avail_kb))
  target_kb=$((total_kb * 88 / 100))
  need_kb=$((target_kb - used_kb))
  if [ "$need_kb" -le 0 ]; then
    echo "El disco ya supera el 88%; esperando 60s..."
  else
    echo "Creando fichero temporal de $((need_kb / 1024)) MiB en $TMP_DISK..."
    fallocate -l "${need_kb}K" "$TMP_DISK"
  fi
  sleep 60
  rm -f "$TMP_DISK"
}

stress_red() {
  echo "[sevilla] Generando tráfico de red RX/TX durante 20s..."
  end=$((SECONDS + 20))
  while [ "$SECONDS" -lt "$end" ]; do
    curl -s http://172.26.2.54/ >/dev/null || true
    curl -s http://localhost:9090/metrics >/dev/null || true
  done
}

case "${1:-}" in
  cpu)   stress_cpu ;;
  ram)   stress_ram ;;
  disco) stress_disco ;;
  red)   stress_red ;;
  todo)  stress_cpu; stress_ram; stress_disco; stress_red ;;
  *)
    echo "Uso: $0 {cpu|ram|disco|red|todo}"
    exit 1
    ;;
esac
