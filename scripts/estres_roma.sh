#!/usr/bin/env bash
set -euo pipefail

# Pruebas de tráfico de red sobre pfSense Roma (vtnet0 - 172.26.2.204)
# Uso: ./estres_roma.sh [trafico|paquetes|todo]

ROMA_IP="${ROMA_IP:-172.26.2.204}"

stress_trafico() {
  echo "[Roma] Enviando ~8 MB HTTPS POST hacia https://${ROMA_IP}/ (alerta Tráfico Alto > 50 KB/s)..."
  python3 - "$ROMA_IP" <<'PY'
import ssl, sys, urllib.request
ip = sys.argv[1]
ctx = ssl._create_unverified_context()
payload = b"X" * 100000  # 100 KB
ok = 0
for _ in range(80):
    try:
        req = urllib.request.Request(f"https://{ip}/", data=payload, method="POST")
        with urllib.request.urlopen(req, context=ctx, timeout=2) as r:
            r.read()
        ok += 1
    except Exception:
        pass
print(f"Peticiones POST completadas: {ok}/80 (~{ok*100} KB enviados)")
PY
}

stress_paquetes() {
  echo "[Roma] Enviando ráfaga de paquetes ICMP + HTTPS para elevar pps en vtnet0..."
  if ! ping -c 300 -i 0.05 "$ROMA_IP" >/dev/null 2>&1; then
    ping -c 100 -i 0.2 "$ROMA_IP" >/dev/null 2>&1 || true
  fi
  python3 - "$ROMA_IP" <<'PY'
import ssl, sys, urllib.request
ip = sys.argv[1]
ctx = ssl._create_unverified_context()
for _ in range(150):
    try:
        with urllib.request.urlopen(f"https://{ip}/", context=ctx, timeout=1) as r:
            r.read(64)
    except Exception:
        pass
PY
  echo "[Roma] Ráfaga de paquetes completada."
}

case "${1:-}" in
  trafico)  stress_trafico ;;
  paquetes) stress_paquetes ;;
  todo)     stress_trafico; stress_paquetes ;;
  *)
    echo "Uso: $0 {trafico|paquetes|todo}"
    exit 1
    ;;
esac
