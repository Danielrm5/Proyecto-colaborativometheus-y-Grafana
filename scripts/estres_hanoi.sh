#!/usr/bin/env bash
set -euo pipefail

# Pruebas de estrés para cada métrica monitorizada en Hanoi (1 vCPU, ~1 GB RAM, 8 GB disco, Apache2)
# Uso: ./estres_hanoi.sh [apache|cpu|ram|disco|caida_apache|todo]
# Nota: 'apache' puede lanzarse desde cualquier equipo; cpu/ram/disco/caida_apache dentro de Hanoi.

HANOI_IP="${HANOI_IP:-172.26.2.54}"
TMP_DISK="/tmp/test_disco_hanoi.bin"
APACHE_STOPPED=0

cleanup() {
  rm -f "$TMP_DISK"
  if [ "$APACHE_STOPPED" -eq 1 ]; then
    systemctl start apache2 || true
  fi
}
trap cleanup EXIT INT TERM

stress_apache() {
  echo "[Hanoi] Estresando Apache2 durante 15s (peticiones/s, tráfico B/s y workers)..."
  if command -v ab >/dev/null 2>&1; then
    ab -t 15 -c 50 -n 1000000 "http://${HANOI_IP}/"
  else
    python3 - "$HANOI_IP" <<'PY'
import sys, time, threading, http.client
host = sys.argv[1]
stop = time.time() + 15.0
ok = [0]
lock = threading.Lock()
def w():
    n = 0
    while time.time() < stop:
        try:
            c = http.client.HTTPConnection(host, 80, timeout=2)
            c.request("GET", "/"); c.getresponse().read(); c.close(); n += 1
        except Exception:
            pass
    with lock: ok[0] += n
ts = [threading.Thread(target=w) for _ in range(40)]
for t in ts: t.start()
for t in ts: t.join()
print(f"Peticiones completadas en 15s: {ok[0]}")
PY
  fi
}

stress_cpu() {
  echo "[Hanoi] Estresando CPU al 100% durante 75s (alerta CPU Alta > 85%)..."
  timeout 75 sha256sum /dev/zero >/dev/null
}

stress_ram() {
  echo "[Hanoi] Reservando ~88% de RAM durante 60s (alerta RAM Alta > 85%)..."
  python3 - <<'PY'
import time
meminfo = {}
with open("/proc/meminfo") as f:
    for line in f:
        k, v = line.split(":", 1)
        meminfo[k] = int(v.strip().split()[0]) * 1024
target_bytes = int(meminfo["MemTotal"] * 0.88)
used_est = meminfo["MemTotal"] - meminfo.get("MemAvailable", meminfo["MemFree"])
alloc_bytes = max(32 * 1024 * 1024, target_bytes - used_est)
print(f"Reservando {alloc_bytes // (1024*1024)} MiB durante 60s...")
buf = bytearray(alloc_bytes)
for i in range(0, len(buf), 4096):
    buf[i] = 1
time.sleep(60)
del buf
PY
}

stress_disco() {
  echo "[Hanoi] Llenando disco raíz hasta ~88% durante 60s (alerta Disco Lleno > 85%)..."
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

stress_caida_apache() {
  echo "[Hanoi] Deteniendo apache2 durante 35s para probar alerta 'Apache Caído'..."
  systemctl stop apache2
  APACHE_STOPPED=1
  sleep 35
  systemctl start apache2
  APACHE_STOPPED=0
  echo "[Hanoi] apache2 restaurado."
}

case "${1:-}" in
  apache)       stress_apache ;;
  cpu)          stress_cpu ;;
  ram)          stress_ram ;;
  disco)        stress_disco ;;
  caida_apache) stress_caida_apache ;;
  todo)         stress_apache; stress_cpu; stress_ram; stress_disco; stress_caida_apache ;;
  *)
    echo "Uso: $0 {apache|cpu|ram|disco|caida_apache|todo}"
    exit 1
    ;;
esac
