# Schnellkonfiguration – Kameras + Kalibrierungs-Spinne (Nachbau-Doku)

Beschreibt, wie die Kamera-Ansicht **und** die Kalibrierungs-Spinne in
[`templates/schnellkonfiguration.html`](../templates/schnellkonfiguration.html)
aufgebaut sind – als Vorlage zum Integrieren an anderer Stelle.

> **Kernpunkt:** Alle Kamera- und Kalibrierungsdaten kommen **direkt aus dem
> Browser vom Autodarts-Board-Manager (Port 3180)**. Die Flask-App ist hier nur
> „Auslieferer" des HTML. Es wird **nicht** `mjpg_streamer` benutzt – das ist ein
> separater Pfad (siehe Abschnitt 6, Abgrenzung).

---

## 1. Flask-Seite

Die Route liefert nur das Template:
```python
@camera_bp.route("/schnellkonfiguration")
def schnellkonfiguration():
    return render_template("schnellkonfiguration.html")
```
(in [`configs/webapp/blueprints/camera.py`](../configs/webapp/blueprints/camera.py))

Dieselbe Spinne gibt es als Einzel-Kamera-Ansicht:
```python
@camera_bp.route("/board-manager/cam/<int:cam_id>")   # cam_id 0,1,2
def board_manager_cam(cam_id):
    darts_url = f"http://{request.host.split(':',1)[0]}:3180"
    return render_template("board_cam.html", cam_id=cam_id, darts_url=darts_url)
```

Optionaler Zusatz-Endpunkt (nur Zeitstempel der Kalibrierdatei, für „zuletzt
kalibriert am"):
```python
@camera_bp.route("/api/calibration/mtime")
# liest /home/peter/.config/autodarts/calibration.json → {exists, mtime, display}
```

---

## 2. Die vier Board-Manager-Endpunkte (Port 3180)

Im Browser abgeleitet, **niemals 127.0.0.1 hardcoden**:
```js
const HOST      = window.location.hostname;
const DARTS_URL = 'http://' + HOST + ':3180';
```

| Endpunkt | Liefert | Verwendung |
|----------|---------|------------|
| `GET /api/streams/cams/<i>` | MJPEG-Stream der Kamera `i` (0,1,2) | `<img src>` |
| `GET /api/cams/state` | Status je Kamera (`isOpened`, `isRunning`) | „Stream gestoppt"-Overlay |
| `GET /api/config/calibration/geometry` | pro Kamera `width`,`height`,`calibrated`,`calibrating`,`fitFailed` | viewBox + Status-Text |
| `GET /api/config/calibration/ellipses` | pro Kamera die Ringe + `bull` + Punkte | die Spinne selbst |

**Anzeige-Mapping:** „Cam1" = Index **0**, „Cam2" = 1, „Cam3" = 2.

### `geometry`-Antwort (gekürzt)
```json
{ "numCams": 3,
  "cams": [ { "slot":0, "width":1280, "height":720,
              "calibrated":false, "calibrating":false, "fitFailed":false,
              "rings":[0.041,0.1,0.57,0.63,0.94], "homography":[…], "k":[…], "d":[…] }, … ] }
```
> Bei **nicht** angesteckten/kalibrierten Kameras ist `width`/`height` = `0`
> → beim Zeichnen auf 1280×720 zurückfallen (sonst viewBox „0 0 0 0" = unsichtbar).

### `ellipses`-Antwort
Objekt mit String-Keys `"0"`,`"1"`,`"2"`. Pro Kamera erwartet der Code:
`doubleOuter`, `doubleInner`, `trebleOuter`, `trebleInner` (Ellipsen),
`bull` (`[x,y]`), `doubleOuterPoints` (`[[x,y],…]`).
**Das Format der Ellipsen ist nicht stabil** – der Parser deckt mehrere ab
(siehe Abschnitt 4). Zum Debuggen Browser-Konsole:
```
curl -s http://<host>:3180/api/config/calibration/ellipses
```

---

## 3. Kamera-Streams + State-Polling

```js
// Streams optimistisch sofort laden
for (let i=0;i<3;i++)
  document.getElementById('cam-img-'+i).src = DARTS_URL + '/api/streams/cams/'+i;

// Status alle 3 s prüfen; bei Tab unsichtbar pausieren (visibilitychange)
async function pollCamState() {
  const r = await fetch(DARTS_URL+'/api/cams/state', {cache:'no-store'});
  const d = await r.json();
  const ok = Array.isArray(d)
    ? d.some(c => c.isOpened===true && c.isRunning===true)
    : (d.isOpened===true && d.isRunning===true);
  setCamsRunning(ok);   // ok=false → „Stream gestoppt"-Overlay, ok=true → Bild neu laden mit ?r=Date.now()
}
```
Cache-Buster `?r=Date.now()` beim Reaktivieren verhindert, dass der Browser ein
altes Standbild cached.

---

## 4. Die Spinne zeichnen (SVG-Overlay)

HTML – **ein** SVG pro Kamera deckungsgleich über dem `<img>`:
```html
<div class="stream-wrap">
  <img id="cam-img-0" src="">
  <svg id="cam-spider-0" class="cam-spider"
       viewBox="0 0 1280 720" preserveAspectRatio="xMidYMid meet"></svg>
</div>
```

`drawSpider(camId)`-Ablauf:
1. viewBox aus `geometry` setzen: `0 0 <width> <height>` (Fallback 1280×720 bei 0).
2. 4 Ringe als Ellipsen in `#00ffcc` zeichnen (`ellipseParams()` normalisiert das Format).
3. Fallback: wenn kein Ellipsen-Objekt, Polygon aus `<ring>Points`.
4. Segmentlinien: von `bull` zu jedem Punkt in `doubleOuterPoints`.
5. Bull als Kreis.
`vector-effect:non-scaling-stroke` hält die Linienstärke unabhängig vom Zoom.

**`ellipseParams(e)` akzeptiert mehrere Formate** (robust gegen AD-Änderungen):
- Flat-Array `[cx, cy, rx, ry, angle]`
- OpenCV-RotatedRect `[[cx,cy],[w,h],angle]`
- Objekt mit `cx/cy/rx/ry` bzw. `center/size/angle`, `width/height`, `radiusX/Y` …

Daten werden einmal geladen und gecacht (`spiderLoaded`); Toggle-Button blendet
nur das SVG ein/aus (`display`), Refresh-Button lädt neu.

### Status-Text je Kamera (aus `geometry`)
```
calibrating → „Kalibrierung läuft…" (orange)
fitFailed   → „✗ Fehler" (rot)
calibrated  → „✓ kalibriert" (grün)
sonst       → „nicht kalibriert" (grau)
```

---

## 5. ⚠ Seitenverhältnis – die häufigste Fehlerquelle

**Symptom:** Spinne ist „verzogen" / passt nicht aufs Bild, obwohl Autodarts selbst
korrekt kalibriert ist. **Ursache:** Bild und SVG wurden unterschiedlich eingepasst.

**Regel zum Nachbau – Bild und SVG müssen identisch skalieren:**
- `<img>` → `object-fit: contain`
- `<svg>` → `preserveAspectRatio="xMidYMid meet"`
- viewBox = **echte** Kamera-Auflösung aus `geometry` (nicht fest 16:9!)

Dann liegen beide bei **jeder** Auflösung (16:9 **und** 4:3) deckungsgleich.

> Historischer Bug: SVG hatte `preserveAspectRatio="none"` + `<img>` fest
> `aspect-ratio:16/9` + `contain`. Bei 16:9-Cams fiel es nicht auf; sobald die
> Cam auf **4:3** stand, lag das Bild eingepasst (mit Rand), die Spinne wurde
> aber auf volle 16:9 gezogen → verzerrt.

In [`board_cam.html`](../templates/board_cam.html) tritt das Problem nicht auf,
weil dort der Container (`#stage`) sich per `width:auto/height:auto` an die native
Bildgröße anpasst → Container-Verhältnis = Bild-Verhältnis = viewBox-Verhältnis.

---

## 6. Abgrenzung: der andere Kamera-Pfad (NICHT für die Spinne)

Für „Kamera einstellen" / Präzisions-Fokus gibt es einen **separaten** Weg, der
mit der Spinne nichts zu tun hat:
- `mjpg_streamer` wird pro Kamera gestartet (`input_uvc.so -d /dev/videoX`,
  `output_http.so -p <STREAM_BASE_PORT + (cam-1)>`).
- Flask proxyt den Stream (`/cam/<id>/proxy.mjpg`, MIME
  `multipart/x-mixed-replace`), Templates `cam_view.html` / `cam_focus.html`.
- Dieser Pfad liest echte `/dev/videoX`-Geräte; die Schnellkonfig-Spinne dagegen
  nutzt ausschließlich die fertigen Board-Manager-Streams auf 3180.

**Für den Spinnen-Nachbau also nur Abschnitt 1–5 relevant.**

---

## 7. Minimal-Checkliste für die Integration woanders

1. Seite ausliefern; im Browser `DARTS_URL` aus `window.location.hostname + ':3180'`.
2. Pro Kamera `<img>` (Stream) + darüber ein `<svg class="cam-spider">`.
3. `geometry` + `ellipses` per `Promise.all` laden.
4. viewBox = `width/height` aus geometry (Fallback 1280×720).
5. Ringe/Bull/Segmente aus `ellipses` zeichnen, `ellipseParams` für Format-Robustheit.
6. **`object-fit:contain` + `preserveAspectRatio="xMidYMid meet"`** (Abschnitt 5!).
7. Optional: `/api/cams/state`-Polling für „Stream gestoppt"-Overlay.
