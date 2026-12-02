# PV-Anlage (OPC-UA-Erzeuger für AdaptiveEnergySystem)

Schlanker 500-kWp-PV-Erzeuger mit OPC-UA-Server und `TickGen`-Synchronisation, aufgeteilt in **3 klare Python-Dateien** + Daten-CSV:

- **`profiles.py`** – Liest `profiles_50hertz.csv` (`summer`, `cloudy`, `winter`) ein + analytische Sinus-Referenzkurve (`sine`).
- **`pv_anlage.py`** – Klasse `PVAnlage` mit dem gesamten Mathe- und Zustandsmodell (`on_tick`, `set_curtailment`, `trigger_fault`, `clear_fault`), komplett ohne Netzwerkcode.
- **`main.py`** – Startet den OPC-UA-Server (`main()`) und synchronisiert sich per Subscription mit `TickGen` (`follow_tickgen()`).

---

## OPC-UA-Schnittstelle

- **Endpoint:** `opc.tcp://<host>:4843/AdaptiveEnergySystem/PVGenerator`
- **Namespace:** `urn:AdaptiveEnergySystem`
- **Security Policy:** `NoSecurity`

| Knoten (`String NodeId` im Namespace `urn:AdaptiveEnergySystem`) | Art | Datentyp | Beschreibung |
| :--- | :--- | :--- | :--- |
| `PVGenerator.CurrentPowerKw` | Variable | `Double` | Aktuelle Einspeiseleistung $P_t$ (kW) |
| `PVGenerator.EnergyDeliveredKwh` | Variable | `Double` | Kumulierte erzeugte Energie $E_t$ (kWh) |
| `PVGenerator.State` | Variable | `String` | `OFF`, `MPPT`, `CURTAILED`, `FAULT` |
| `PVGenerator.PowerForecast` | Variable | `Double[k]` | Persistenz-Prognose für die nächsten $k$ Ticks (kW) |
| `PVGenerator.AvailableFlexibility` | Variable | `Double[2]` | `[FlexDown, FlexUp]` (kW) |
| `PVGenerator.SimulationTime` | Variable | `DateTime` | Zeitstempel des letzten verarbeiteten Ticks (UTC) |
| `PVGenerator.TickGenConnected` | Variable | `Boolean` | Verbindungsstatus zum `TickGen` |
| `PVGenerator.Configuration.*` | Properties | `Double` | `P_Min`, `P_Max`, `P_CutIn`, `UpRampRate`, `DownRampRate`, `FuelCost`, `MaintenanceCost`, `StartupCost`, `ShutdownCost` |
| `PVGenerator.SetCurtailment(P_Limit)` | Method | `Double` $\to$ `[]` | Leistungsdeckel $[0..500]$ kW ab nächstem Tick (sonst `BadOutOfRange`) |
| `PVGenerator.TriggerFault()` | Method | `[]` $\to$ `[]` | Simuliert sofortigen Ausfall (`State="FAULT"`, $P_t = 0$) |
| `PVGenerator.ClearFault()` | Method | `[]` $\to$ `[]` | Setzt `FAULT` zurück auf `OFF` |

### Umgebungsvariablen

| Variable | Standard (lokal / Docker) | Beschreibung |
| :--- | :--- | :--- |
| `PV_HOST` | `127.0.0.1` / `0.0.0.0` | Bind-Adresse des OPC-UA-Servers |
| `PV_PORT` | `4843` | OPC-UA-Port |
| `TICKGEN_URL` | `opc.tcp://127.0.0.1:4840/...` / `opc.tcp://tickgen:4840/...` | Endpoint des `TickGen`-Servers |
| `PV_PROFILE` | `summer` | Tagesprofil: `summer`, `cloudy`, `winter` oder `sine` |
| `PV_FORECAST_STEPS` | `4` | Prognosehorizont $k$ in Ticks |

---

## Variante A: Lokal ohne Docker starten (2 PowerShell-Fenster)

### 0. Einmalige Installation
```powershell
pip install -r requirements.txt
```

### 1. Terminal 1 – `TickGen` starten
Im Nachbarordner `../AdaptiveEnergySystem` den Taktgeber mit automatischem Start (96 Ticks = 24h, jede Sekunde 1 Tick, 3s Startverzögerung) starten:

```powershell
cd ..\AdaptiveEnergySystem
$env:TICKGEN_START_TICKS = "96"
$env:TICKGEN_TICK_INTERVAL_SECONDS = "1"
$env:TICKGEN_START_DELAY_SECONDS = "3"
$env:TICKGEN_START_TIME = "2026-06-21T05:00:00Z"
cargo run -p tickgen
```

### 2. Terminal 2 – PV-Server starten
In diesem Ordner (`PV-Anlage`):

```powershell
# Optional Profil wählen: summer (Standard) | cloudy | winter | sine
$env:PV_PROFILE = "summer"
python main.py
```

Der PV-Server läuft auf `opc.tcp://127.0.0.1:4843/AdaptiveEnergySystem/PVGenerator` und gibt jeden eintreffenden Tick live in der Konsole aus.

---

## Variante B: Zusammen mit Docker starten

### Option 1: Direkt in `../AdaptiveEnergySystem/docker-compose.yaml` einhängen
Unter `services:` in `../AdaptiveEnergySystem/docker-compose.yaml` ergänzen:

```yaml
  pv:
    build:
      context: ../PV-Anlage
    environment:
      PV_PROFILE: summer
      TICKGEN_URL: opc.tcp://tickgen:4840/AdaptiveEnergySystem/TickGen
    ports:
      - "4843:4843"
    networks:
      - powergrid
    depends_on:
      - tickgen
```

Danach im Ordner `../AdaptiveEnergySystem` starten:

```powershell
docker compose up --build tickgen pv
```

### Option 2: Direkt aus `PV-Anlage` starten (ohne `AdaptiveEnergySystem` anzufassen)
Wenn `TickGen` in `../AdaptiveEnergySystem` läuft (`docker compose up --build tickgen`), reicht in diesem Ordner (`PV-Anlage`):

```powershell
docker compose up --build
```

*(Profil in `docker-compose.yaml` unter `PV_PROFILE` auf `summer`, `cloudy`, `winter` oder `sine` umstellbar.)*

*(Hinweis: Wenn `TickGen` in Docker läuft, steht in dessen `.env` als `TICKGEN_DISCOVERY_URL` der Hostname `tickgen`. Starte `main.py` in dem Fall ebenfalls in Docker wie oben, damit `tickgen` aufgelöst wird.)*

---

## Kurztest von außen (z. B. Drosselung auf 350 kW senden)

Mit UaExpert auf `opc.tcp://127.0.0.1:4843/AdaptiveEnergySystem/PVGenerator` verbinden – oder kurz per Python in einem dritten Terminal:

```powershell
python -c "import asyncio; from asyncua import Client, ua
async def run():
    async with Client('opc.tcp://127.0.0.1:4843/AdaptiveEnergySystem/PVGenerator') as c:
        ns = await c.get_namespace_index('urn:AdaptiveEnergySystem')
        pv = c.get_node(ua.NodeId('PVGenerator', ns))
        m = c.get_node(ua.NodeId('PVGenerator.SetCurtailment', ns))
        await pv.call_method(m, ua.Variant(350.0, ua.VariantType.Double))
asyncio.run(run())"
```
