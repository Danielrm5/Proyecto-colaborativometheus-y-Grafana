# Monitorizacion-de-Servicios

Daniel Romero Marín y Álvaro García Alcázar

## Índice

- [1.- Introducción](#punto-1)
- [2.- Monitorización Servidor Sevilla](#punto-2)
- [3.- Monitorización Servidor Web Hanoi](#punto-3)
- [4.- Monitorización Firewall Roma](#punto-4)
- [5.- Monitorización de la Red](#punto-5)
- [6.- Alertas](#punto-6)
- [7.- Guión Resumido](#punto-7)

---

<a id="punto-1"></a>

## 1. Introducción

Somos DevOps RC, S.A., una empresa dedicada a la monitorización de
sistemas informáticos, con sede en Coria del Río (Sevilla). En el servidor de
nuestra oficina tenemos instalados Prometheus y Grafana. Monitorizamos
sus parámetros básicos: CPU, memoria RAM, disco y red.

Actualmente también monitorizamos un servidor web situado en Hanói
(Vietnam). Nos han contratado en Roma (Italia) para monitorizar
un firewall pfSense u OPNsense.

Nuestro trabajo consiste en centralizar la monitorización de los tres
sistemas en el servidor de Sevilla y recibir alertas cuando se produzcan
incidencias. Trabajamos en un grupo de dos los alumnos Daniel Romero Marín y Álvaro García Alcázar.

<p align="center">
  <img src="./img/Esquema-Red.jpg" alt="Esquema de Red" width="90%">
</p>

### Arquitectura y comprobación inicial

| Nodo | Tipo / IP (`vmbr0`) | Servicios y exporters | Comprobación en Prometheus |
| :--- | :--- | :--- | :--- |
| **`sevilla`** | LXC Debian 13 · `172.26.24.188` | Prometheus (`:9090`), Grafana (`:3000`), `node_exporter` (`:9100`), `snmp_exporter` (`:9116`) | Jobs `prometheus` (`5s`) y `node` (`15s`) en estado **UP** |
| **`Hanoi`** | LXC Debian 13 · `172.26.2.54` | Apache2 (`:80`), `node_exporter` (`:9100`), `apache_exporter` (`:9117`) | Jobs `node` y `apache` (`15s`) en estado **UP** |
| **`Roma`** | VM pfSense 2.6.0 · `172.26.2.204` | Firewall (`:443`), `snmpd` (SNMP v2c, UDP `161`, comunidad `public`) | Job `pfsense_snmp` vía `:9116` (`5s`) en estado **UP** |

- **Verificación inicial**: los **5 targets** configurados en `/etc/prometheus/prometheus.yml` (validado con `promtool check config`) figuran en estado **UP**, y el Data Source `Prometheus` (`http://localhost:9090`) en Grafana responde *Successfully queried the Prometheus API*.

---

<a id="punto-2"></a>

## 2. Dashboard individual de Sevilla

Monitoriza los parámetros básicos del servidor donde se alojan Prometheus y Grafana (instance="sevilla"):

http://172.26.24.188:3000/d/dash-sevilla/sevilla-parametros-basicos

![Dashboard Sevilla](./img/dashboard_sevilla.png)

### Métricas monitorizadas (`node_exporter` `:9100`)

| Panel | Tipo | Consulta PromQL |
| :--- | :--- | :--- |
| **sevilla - CPU (%)** | Gauge | `100 - (avg(rate(node_cpu_seconds_total{instance="sevilla",mode="idle"}[30s])) * 100)` |
| **sevilla - RAM (%)** | Gauge | `(1 - (node_memory_MemAvailable_bytes{instance="sevilla"} / node_memory_MemTotal_bytes{instance="sevilla"})) * 100` |
| **sevilla - Almacenamiento / (%)** | Gauge | `(1 - (node_filesystem_avail_bytes{instance="sevilla",mountpoint="/"} / node_filesystem_size_bytes{instance="sevilla",mountpoint="/"})) * 100` |
| **sevilla - Evolución CPU / RAM / Disco (%)** | Time series | Las 3 métricas anteriores en serie temporal |
| **sevilla - Red RX / TX (B/s)** | Time series | `rate(node_network_receive_bytes_total{instance="sevilla",device!="lo"}[30s])` y `transmit` |

### Comprobaciones de monitorización y alertas (`scripts/estres_sevilla.sh`)

Ejecutables dentro de `sevilla` (`172.26.24.188`) para validar paneles y disparo de alertas en Discord:

- **CPU (alerta `> 85%`, `for: 10s`)**: `timeout 75 sha256sum /dev/zero >/dev/null & timeout 75 sha256sum /dev/zero >/dev/null & wait` (`./scripts/estres_sevilla.sh cpu`).
- **RAM (alerta `> 85%`, `for: 30s`)**: `./scripts/estres_sevilla.sh ram` — reserva ~88% de RAM durante 60s y libera automáticamente.
- **Disco `/` (alerta `> 85%`, `for: 30s`)**: `./scripts/estres_sevilla.sh disco` — llena `/tmp` con `fallocate` hasta ~88% durante 60s y borra el fichero al finalizar.
- **Red `eth0`**: `./scripts/estres_sevilla.sh red` — bucle de peticiones `curl` durante 20s para validar picos de tráfico RX/TX en el panel.

---

<a id="punto-3"></a>

## 3. Dashboard individual de Hanoi y Apache

Combina los parámetros básicos del sistema (CPU, RAM, Disco /, Red RX/TX de instance="Hanoi") con las métricas del servidor web Apache (job="apache"):

Hanoi: http://172.26.24.188:3000/d/dash-hanoi/hanoi-parametros-basicos-y-servidor-web

Web Apache: http://172.26.24.188:3000/d/apache-hanoi-web/monitorizacion-servidor-web-apache

![Dashboard Hanoi](./img/dashboard_hanoi_estres.png)

![Dashboard Apache](./img/dashboard_apache_estres.png)

### Métricas del servicio web (`apache_exporter` `:9117` y `node_exporter` `:9100`)

En `Hanoi` (`172.26.2.54`), `apache_exporter` (`:9117`) lee `http://localhost/server-status/?auto` (`mod_status` en Apache2 `:80`) y `node_exporter` (`:9100`) recoge CPU, RAM, disco `/` y red `eth0`:

| Panel Apache | Tipo | Consulta PromQL |
| :--- | :--- | :--- |
| **Estado Apache** | Stat | `apache_up{job="apache"}` |
| **Peticiones Totales** | Stat | `apache_accesses_total{job="apache"}` |
| **Peticiones/s Apache** | Time series | `rate(apache_accesses_total{job="apache"}[30s])` |
| **Tráfico Apache (B/s)** | Time series | `rate(apache_sent_kilobytes_total{job="apache"}[30s]) * 1024` |
| **Workers (Busy vs Idle)** | Time series | `apache_workers{job="apache",state="busy"}` y `state="idle"` |

### Comprobaciones de carga, servicio y alertas (`scripts/estres_hanoi.sh`)

- **Estrés web Apache** (`req/s`, tráfico y *workers*): `ab -t 15 -c 50 -n 1000000 http://172.26.2.54/` (`./scripts/estres_hanoi.sh apache`, ejecutable desde cualquier equipo).
- **CPU (alerta `> 85%`, `for: 10s`)**: `timeout 75 sha256sum /dev/zero >/dev/null` (`./scripts/estres_hanoi.sh cpu`, dentro de `Hanoi`).
- **RAM y Disco `/` (alertas `> 85%`, `for: 30s`)**: `./scripts/estres_hanoi.sh ram` y `./scripts/estres_hanoi.sh disco` (~88% durante 60s con limpieza automática).
- **Caída controlada de Apache (alerta `Apache Caído`, `apache_up < 1` durante `15s`)**: `systemctl stop apache2 && sleep 35 && systemctl start apache2` (`./scripts/estres_hanoi.sh caida_apache`).

---

<a id="punto-4"></a>

## 4. Dashboard individual de Roma - pfSense

Monitoriza en tiempo real la interfaz WAN (`vtnet0`) del firewall pfSense `Roma` a través de `pfsense_snmp`

http://172.26.24.188:3000/d/dash-roma/roma-pfsense-trafico-de-red

![Dashboard Roma](./img/dashboard_roma_trafico.png)

### Configuración SNMP y métricas monitorizadas (`pfsense_snmp`)

`Roma` (`172.26.2.204`, pfSense CE `2.6.0`) expone `snmpd` (SNMP v2c, UDP `161`, comunidad `public`, regla *pass* en WAN `vtnet0` para `172.26.0.0/16`) y `snmp_exporter` (`:9116`, módulo `if_mib`) en `sevilla` realiza *scrape* cada `5s`:

| Panel | Tipo | Consulta PromQL |
| :--- | :--- | :--- |
| **Roma - Estado SNMP** | Stat | `up{job="pfsense_snmp"}` |
| **Roma - Estado Interfaz WAN (`vtnet0`)** | Stat | `ifOperStatus{job="pfsense_snmp",ifName="vtnet0"}` |
| **Roma - Tráfico de Red `vtnet0` (B/s)** | Time series | `rate(ifHCInOctets{job="pfsense_snmp",ifName="vtnet0"}[15s])` y `ifHCOutOctets` |
| **Roma - Paquetes Unicast/s (`vtnet0`)** | Time series | `rate(ifInUcastPkts{job="pfsense_snmp",ifName="vtnet0"}[15s])` y `ifOutUcastPkts` |
| **Roma - Errores de Red/s (`vtnet0`)** | Time series | `rate(ifInErrors{job="pfsense_snmp",ifName="vtnet0"}[15s])` y `ifOutErrors` |

### Comprobaciones de tráfico y alertas (`scripts/estres_roma.sh`)

Ejecutables desde `sevilla` o el equipo físico para validar métricas SNMP y alertas en Discord:

- **Tráfico entrante alto (alerta `> 50000 B/s`, `for: 10s`)**: `./scripts/estres_roma.sh trafico` — envía 80 peticiones HTTPS POST de 100 KB (`~8 MB`) contra `https://172.26.2.204/`.
- **Generar ráfaga de paquetes (`pps` en `vtnet0`)**: `./scripts/estres_roma.sh paquetes` — 150 peticiones HTTPS rápidas + ráfaga ICMP con `ping -c 300 -i 0.05 172.26.2.204 >/dev/null 2>&1 || ping -c 100 -i 0.2 172.26.2.204 >/dev/null`.
- **Pico máximo de tráfico y paquetes en Grafana (`MB/s` y miles de `p/s`, 45s)**: `./scripts/estres_roma.sh pico` — flood ICMP con paquetes de `1450 B` mediante `timeout -s INT 45 ping -f -q -s 1450 172.26.2.204` (como `root`) para disparar al máximo las gráficas de `vtnet0` y la alerta `> 50000 B/s` en Discord.
- **Disponibilidad del firewall (alerta `Firewall Roma Caído`)**: valida `up{job="pfsense_snmp"} < 1` durante `15s` y el estado operacional de la interfaz (`ifOperStatus`).

---

<a id="punto-5"></a>

## 5. Dashboard General

Reúne en una única pantalla un panel de acceso rápido (Dashboards Individuales) junto con tres filas organizadas para Sevilla, Hanoi y Roma, permitiendo supervisar toda la infraestructura de un vistazo:

![Dashboard general](./img/dashboard_general.png)

Disponible en `http://172.26.24.188:3000/d/dash-general` con refresco automático cada `5s` sobre la red común `vmbr0` (`172.26.0.0/16`).

### Comprobación global de la red y los servicios

- **Acceso rápido**: enlaces directos a los dashboards individuales de `Sevilla`, `Hanoi`, `Apache` y `Roma`.
- **Sevilla (`172.26.24.188`)**: CPU, RAM, disco `/` y tráfico RX/TX en `eth0` del servidor central de monitorización.
- **Hanoi (`172.26.2.54`)**: recursos del sistema, estado `UP/DOWN` de Apache y tasa de peticiones/s.
- **Roma (`172.26.2.204`)**: estado SNMP del firewall, tráfico RX/TX (`B/s`) y paquetes unicast/s (`pps`) en `vtnet0`, permitiendo correlacionar picos de red entre nodos en una sola pantalla.

---

<a id="punto-6"></a>

## 6. Pruebas de estrés, tráfico de red y alertas en Discord

Para validar tanto la monitorización en tiempo real como el sistema de notificaciones, se configuraron **7 reglas de alerta** en Grafana conectadas a **Discord** y se ejecutaron pruebas reales de tráfico y carga sobre `Roma` y `Hanoi`.

---

### 1. Configuración de Alerting con Discord

En Grafana, las alertas se evalúan de forma centralizada desde **Alerting** contra Prometheus y se envían a un único **Contact Point** de tipo `discord`:

- **Contact Point**: `Discord` (Webhook conectado al canal de Discord, *Test* y metadata verificados).
- **Notification Policy**: política por defecto dirigida a `Discord` (`group_wait: 10s`, `group_interval: 1m`, `repeat_interval: 1h`, con notificaciones `Resolved` habilitadas).

![Contact Point Discord y política de notificación en Grafana](./img/13_grafana_contact_point_discord.png)

#### Reglas de alerta creadas (Carpeta `Alertas Infraestructura`, evaluación cada `10s`)

| Regla | Expresión PromQL | Umbral / `for` | Dashboard enlazado |
| :--- | :--- | :--- | :--- |
| **CPU Alta (Sevilla / Hanoi)** | `100 - (avg by (instance) (rate(node_cpu_seconds_total{mode="idle"}[1m])) * 100)` | `> 85%` durante `10s` | `dash-general` |
| **RAM Alta (Sevilla / Hanoi)** | `(1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)) * 100` | `> 85%` durante `30s` | `dash-general` |
| **Disco Lleno (Sevilla / Hanoi)** | `(1 - (node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"})) * 100` | `> 85%` durante `30s` | `dash-general` |
| **Nodo Caído (Sevilla / Hanoi)** | `up{job="node"}` | `< 1` durante `15s` | `dash-general` |
| **Apache Caído (Hanoi)** | `apache_up{job="apache"}` | `< 1` durante `15s` | `dash-hanoi` |
| **Firewall Roma Caído (pfSense SNMP)** | `up{job="pfsense_snmp"}` | `< 1` durante `15s` | `dash-roma` |
| **Tráfico Alto en Firewall Roma (`vtnet0`)** | `rate(ifHCInOctets{job="pfsense_snmp",ifName="vtnet0"}[1m])` | `> 50000 B/s` durante `10s` | `dash-roma` |

![Listado de las 7 reglas de alerta en Grafana](./img/12_grafana_alertas.png)

---

### 2. Prueba de estrés en `Hanoi` (ApacheBench y CPU)

#### A) Prueba de estrés HTTP de 10 segundos con ApacheBench (`ab`)
Se lanzaron peticiones HTTP concurrentes contra `http://172.26.2.54/` durante 10 segundos:

```bash
ab -t 10 -c 50 -n 500000 http://172.26.2.54/
```

**Resultados obtenidos:**
- **Duración**: `10.000 s`
- **Peticiones completadas**: `181.576` (`0` fallidas)
- **Tasa media**: **`18.157,35 req/s`**
- **Tráfico transferido**: `90,06 MB` (`8.795,11 KB/s`)

#### B) Prueba de estrés sostenida de CPU (disparo de alerta en Discord)
Dado que la regla **CPU Alta** promedia el último minuto (`[1m]`), se generó carga sostenida en `Hanoi` durante **75 segundos** (`timeout 75 sha256sum /dev/zero >/dev/null &`) junto con peticiones `ab`.

**Evolución observada hasta el disparo de la alerta:**
- `[00s]` `Hanoi_CPU=0.9%` (`inactive`)
- `[25s]` `Hanoi_CPU=46.1%` (`inactive`)
- `[40s]` `Hanoi_CPU=79.0%` (`inactive`)
- `[55s]` `Hanoi_CPU=100.0%` (`inactive` -> `[65s]` `pending`)
- `[75s]` **`Hanoi_CPU=100.0%`** → **`rule_state=firing`** en Alertmanager, enviando a Discord:
  > `Uso de CPU > 85% en Hanoi (100.0%)`

En la captura del dashboard de **Hanoi** y en el de **Apache** se observan perfectamente tanto los picos de peticiones/tráfico/workers durante el test con `ab` como la subida al **100%** de CPU:

![Picos de estrés en el dashboard de Hanoi](./img/08_dashboard_hanoi_estres.png)

![Picos de peticiones y workers en el dashboard de Apache](./img/09_dashboard_apache_estres.png)

---

### 3. Prueba de tráfico de red en `Roma` (pfSense) y disparo de alerta

Para comprobar la monitorización SNMP de `Roma` (`172.26.2.204`) y disparar la regla **`Tráfico Alto en Firewall Roma (vtnet0)`**, se enviaron **80 peticiones HTTPS POST** de 100 KB (`~8 MB` totales) contra `https://172.26.2.204/`.

**Evolución observada en Prometheus y Alertmanager:**
- `[00s]` `rate=1.367 B/s` (`inactive`)
- `[02s]` `rate=159.543 B/s` (supera el umbral de `50.000 B/s`)
- `[12s]` `rate=159.391 B/s` (`pending`)
- `[22s]` **`rate=160.659 B/s`** → **`rule_state=firing`** en Alertmanager, enviando a Discord:
  > `Tráfico entrante alto en Roma vtnet0 (> 50 KB/s): 159468 B/s`

**Generar ráfaga de paquetes (`pps` en `vtnet0`):**

```bash
ping -c 300 -i 0.05 172.26.2.204 >/dev/null 2>&1 || ping -c 100 -i 0.2 172.26.2.204 >/dev/null
```

**Generar pico máximo de tráfico (`MB/s`) y miles de paquetes/s (`pps`) en Grafana (45s, dispara alerta en Discord):**

```bash
timeout -s INT 45 ping -f -q -s 1450 172.26.2.204
```

*(Ejecutar como `root` desde `sevilla` o cualquier equipo de la red; `-f` envía paquetes en modo flood a máxima velocidad durante 45 segundos y `-q` muestra solo el resumen final).*

En la gráfica de **Roma (pfSense)** se aprecia claramente el pico de bytes entrantes/salientes (`RX/TX`) y paquetes por segundo en `vtnet0`:

![Pico de tráfico de red en el dashboard de Roma pfSense](./img/10_dashboard_roma_trafico.png)

---

### 4. Resumen de scripts de comprobación

Todos los scripts en `./scripts/` incorporan límites de tiempo y limpieza automática (`trap`), permitiendo verificar estados `Firing` y `Resolved` en Discord:

- **`./scripts/estres_sevilla.sh`** (`{cpu|ram|disco|red|todo}`): ejecución en `sevilla` (`172.26.24.188`) para validar CPU, RAM, disco `/` y red `eth0`.
- **`./scripts/estres_hanoi.sh`** (`{apache|cpu|ram|disco|caida_apache|todo}`): ejecución en `Hanoi` (`172.26.2.54`, salvo `apache` desde cualquier equipo) para validar carga HTTP, recursos y caída de `apache2`.
- **`./scripts/estres_roma.sh`** (`{trafico|paquetes|pico|todo}`): ejecución desde `sevilla` o el equipo físico para validar tráfico HTTPS (`B/s`), ráfagas de paquetes (`pps`) y pico alto sostenido con ICMP en `vtnet0`.

---

<a id="punto-7"></a>

## 7. Guión Resumido: Conexión y Comprobaciones

DevOps RC, S.A. — Daniel Romero Marín y Álvaro García Alcázar ·
Infraestructura: Sevilla (LXC), Hanoi (LXC) y Roma (pfSense)

---

### 1. Cómo se conectan las cosas

En **Sevilla** (`172.26.24.188`) están **Prometheus** (`:9090`), que recoge
    las métricas periódicamente, y **Grafana** (`:3000`), conectado a Prometheus
    (`http://localhost:9090`) para mostrar las gráficas y enviar alertas a
    **Discord**.

- **Sevilla (`172.26.24.188`, parámetros básicos):** `node_exporter` (`:9100`)
    envía CPU, RAM, disco `/` y red `eth0` a Prometheus.
- **Hanoi (`172.26.2.54`, servidor web Apache):** `node_exporter` (`:9100`)
envía recursos del sistema y `apache_exporter` (`:9117`, leyendo
`/server-status`) envía peticiones, tráfico y *workers* de Apache.
- **Roma (`172.26.2.204`, firewall pfSense):** activa **SNMP v2c** (UDP `161`,
comunidad `public`). Desde Sevilla, `snmp_exporter` (`:9116`) consulta la
interfaz WAN `vtnet0` y entrega el tráfico a Prometheus.

![Esquema de Red](./img/Esquema-Red.jpg)

*Esquema de Red*

---

### 2. Cómo se comprueba (estrés y resultado)

#### Sevilla — Parámetros básicos

Ejecutar **dentro de `sevilla`**:

- **CPU (75s):**

```bash
timeout 75 sha256sum /dev/zero >/dev/null & timeout 75 sha256sum /dev/zero
>/dev/null & wait
```

- **RAM (~1,4 GB, 60s):**

```bash
python3 -c 'import time; b=bytearray(b"\x01")*(1400*1024*1024);
time.sleep(60)'
```

- **Disco `/` (+5 GB temporal, 60s):**

```bash
fallocate -l 5G /tmp/test_disco.bin && sleep 60 && rm -f /tmp/test_disco.bin
```

- **Red `eth0` (20s):**

```bash
end=$((SECONDS+20)); while [ "$SECONDS" -lt "$end" ]; do curl -s
http://172.26.2.54/ >/dev/null; done
```

![Resultado Sevilla](./img/dashboard_sevilla.png)

*Resultado Sevilla*

#### Hanoi — Servidor Web Apache y CPU

- **Estrés web Apache (desde `sevilla` o cualquier equipo):**

```bash
ab -t 15 -c 50 -n 1000000 http://172.26.2.54/
```

![Resultado Apache en Hanoi](./img/dashboard_apache_estres.png)

*Resultado Apache en Hanoi*

- **Estrés de CPU (75s) y caída de Apache (35s) (dentro de `Hanoi`):**

```bash
timeout 75 sha256sum /dev/zero >/dev/null
```

```bash
systemctl stop apache2 && sleep 35 && systemctl start apache2
```

![Resultado Hanoi](./img/dashboard_hanoi_estres.png)

*Resultado Hanoi*

#### Roma — Tráfico en pfSense (vtnet0)

Ejecutar **desde `sevilla` o el equipo físico**:

- **Ráfaga HTTPS POST (~8 MB, supera 50 KB/s y dispara alerta):**

```bash
python3 - <<'PY'
import ssl, urllib.request
ctx = ssl._create_unverified_context()
for _ in range(80):
    try:
        urllib.request.urlopen(urllib.request.Request("https://172.26.2.204/",
            data=b"X"*100000, method="POST"), context=ctx, timeout=2).read()
    except Exception: pass
PY
```

- **Ráfaga de paquetes (ICMP):**

```bash
ping -c 300 -i 0.05 172.26.2.204 >/dev/null 2>&1 || ping -c 100 -i 0.2
172.26.2.204 >/dev/null
```

- **Pico máximo de tráfico y paquetes en Grafana (MB/s y miles de p/s, 45s — dispara alerta en Discord):**

```bash
timeout -s INT 45 ping -f -q -s 1450 172.26.2.204
```

![Resultado Roma pfSense](./img/dashboard_roma_trafico.png)

*Resultado Roma pfSense*

#### Vista general

![Dashboard General](./img/dashboard_general.png)

*Dashboard General*
