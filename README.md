# Dynamic Notch

Turns the notch of your MacBook into something useful – it looks like it was made by Apple. Move the pointer onto the notch and click: a small black panel unfolds with the widgets you choose.

[Deutsch weiter unten ↓](#deutsch)

![Dynamic Notch](docs/notch.png)

## Features

- **Widgets you pick yourself** – choose, sort and resize them (small / medium) in the **Customize** window, with a **live preview** of the notch.
- **Podcast** – controls the episode playing in Apple Podcasts (±15/30 s, seek).
- **Now Playing** – anything that plays: Music, Spotify, YouTube in the browser …
- **Weather** – temperature, conditions, high/low and the next hours ([Open‑Meteo](https://open-meteo.com), no API key).
- **Calendar** – today, the week and your next events.
- **Batteries** – like Apple's widget: rings for your **iPhone/iPad**, **AirPods** (and their case), Beats, Magic Mouse/Keyboard/Trackpad and optionally the MacBook. The last known level stays visible (dimmed) when a device is out of reach.
- **Clock**, **Battery** (ring with time left), **System** (CPU, GPU and memory load).
- **Wattmeter** – consumption, charging power and time left, with the last 60 minutes. The readings come from the free app [WattMeter](https://github.com/Loublitz911/WattMeter), which must be running.
- **Note**, **Apps** (launch your favourite apps) and a **Custom widget** that shows the output of any Terminal command.
- **Live activity**: while something plays, the closed notch shows the artwork and animated bars – like the Dynamic Island.
- **Shelf**: drag files onto the notch to keep them at hand, drag them out again or send them via AirDrop.
- Haptic feedback on the trackpad when the pointer reaches the notch, optional opening on hover, start at login.

![Customize window](docs/customize.png)

## Requirements

| | |
|---|---|
| Mac | **MacBook with Apple silicon** (M1 or newer) – with or without a notch |
| macOS | **14 Sonoma or newer** |

Tested on a MacBook Pro (M4 Pro) with macOS 27. On Macs without a notch a small black notch is shown at the top centre of the screen.

## Installation

1. Download `DynamicNotch-x.y.z.zip` from the [latest release](../../releases/latest) and unzip it.
2. Move **Dynamic Notch.app** into your **Applications** folder.
3. Open it. Because the app is not signed with a paid Apple developer certificate, macOS blocks it the first time: open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. Alternatively, in Terminal: `xattr -dr com.apple.quarantine "/Applications/Dynamic Notch.app"`
4. For the Wattmeter widget, also install [WattMeter](https://github.com/Loublitz911/WattMeter/releases/latest).

The app has no Dock icon. Open the notch and click the **gear** for *Customize …*, settings and *Quit*.

### Build it yourself

You only need the Xcode Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/Loublitz911/DynamicNotch.git
cd DynamicNotch
./build.sh            # builds "build/Dynamic Notch.app"
./build.sh --install  # builds, copies to /Applications and starts it
```

## iPhone and iPad in the Batteries widget

macOS only shares the iPhone battery the way Finder talks to iPhones:

1. Connect the iPhone with a **data** cable, unlock it and tap **Trust**.
2. In Finder, select the iPhone in the sidebar and turn on **Show this iPhone when on Wi‑Fi**.

From then on the level also appears without a cable while both are on the same Wi‑Fi (checked about once a minute).

AirPods appear while they are connected to the Mac or when you open their case near the Mac.

## Customizing

Gear → **Customize …** opens a window with a preview at the top. Click a widget in the preview or in the list to edit it, drag the list to reorder, use **+ / –** or the gallery to add and remove widgets. Your selection is stored as JSON in `~/Library/Application Support/DynamicNotch/widgets.json` – you can also edit that file directly and reload it from the window.

## Privacy and how it works

- **Network:** only the weather widget goes online. It asks Open‑Meteo for the forecast (location rounded to ~1 km). If macOS cannot determine your location, the approximate location is looked up from your IP address (ipwho.is). You can avoid both location lookups by entering a city in the weather settings.
- **Location, calendar and Bluetooth** are only requested when you use those widgets. Bluetooth is needed for AirPods: the app reads connected headphones and the status message AirPods broadcast when their case is opened (only your own paired AirPods, only nearby).
- **iPhone/iPad battery** is read with Apple's private *MobileDevice* framework – the same way Finder talks to a trusted device.
- **Now Playing / Podcast** uses Apple's private *MediaRemote* framework. Since macOS 15.4 only Apple programs may read it, so a tiny helper is loaded into the system's `/usr/bin/perl`.
- **Haptics** use the trackpad's actuator directly (private *MultitouchSupport* framework), because the public API only works for the active app.
- **Custom widgets** run the command you enter with `/bin/zsh` – only add commands you trust.
- The **Wattmeter** widget reads the values that WattMeter shares locally (a distributed notification every second and `~/Library/Application Support/WattMeter/live.json`).

Private frameworks may change with future macOS versions; the app then falls back where possible.

## License

[MIT](LICENSE)

---

<a name="deutsch"></a>

## Deutsch

Dynamic Notch macht den Notch deines MacBooks nützlich – im Stil von Apple. Zeiger auf den Notch, klicken: Ein kleines schwarzes Fenster klappt auf, mit den Widgets, die du dir aussuchst.

**Widgets:** Podcast, Jetzt läuft (Musik, Spotify, YouTube …), Wetter, Kalender, Uhr, Batterie, **Batterien** wie bei Apple (iPhone, AirPods mit Case, Maus/Tastatur, optional MacBook), System (CPU, GPU, RAM), Wattmeter (braucht die App [WattMeter](https://github.com/Loublitz911/WattMeter)), Notiz, Apps und ein **eigenes Widget**, das die Ausgabe eines Terminal-Befehls zeigt. Auswählen, sortieren und Größe ändern im Fenster **Notch anpassen** mit Live-Vorschau. Dazu: Live-Aktivität bei geschlossenem Notch, Ablage für Dateien (mit AirDrop), haptisches Feedback, Öffnen beim Darüberfahren, Start beim Anmelden.

**Voraussetzungen:** MacBook mit Apple-Chip (M1 oder neuer) und macOS 14 oder neuer. Ohne Notch erscheint oben in der Mitte ein kleiner schwarzer Notch.

**Installation:**
1. `DynamicNotch-x.y.z.zip` aus dem [neuesten Release](../../releases/latest) laden und entpacken.
2. **Dynamic Notch.app** in den Ordner **Programme** ziehen.
3. Öffnen. Beim ersten Mal blockiert macOS die App: **Systemeinstellungen → Datenschutz & Sicherheit** öffnen und auf **Trotzdem öffnen** klicken. Alternativ im Terminal: `xattr -dr com.apple.quarantine "/Applications/Dynamic Notch.app"`
4. Für das Wattmeter-Widget zusätzlich [WattMeter](https://github.com/Loublitz911/WattMeter/releases/latest) installieren und öffnen.

Die App hat kein Dock-Symbol. Notch öffnen und auf das **Zahnrad** klicken: *Notch anpassen …*, Einstellungen und *Beenden*.

**iPhone im Batterien-Widget:** iPhone einmal mit einem Datenkabel anschließen, entsperren und „Vertrauen“ tippen. Dann im Finder in der Seitenleiste das iPhone wählen und **„Dieses iPhone anzeigen, wenn WLAN verbunden ist“** einschalten – danach klappt es auch ohne Kabel im selben WLAN. AirPods erscheinen, solange sie verbunden sind oder ihr Case in der Nähe geöffnet wird.

**Datenschutz:** Nur das Wetter-Widget geht ins Internet (Open-Meteo; Standort auf ~1 km gerundet). Findet macOS deinen Standort nicht, wird er grob über die IP-Adresse geschätzt (ipwho.is) – trägst du in den Wetter-Einstellungen eine Stadt ein, entfällt beides. „Jetzt läuft“ und die Haptik nutzen interne Apple-Schnittstellen (Details oben auf Englisch).

**Selbst bauen:** Mit den Xcode-Befehlszeilenwerkzeugen im Projektordner `./build.sh --install` ausführen.
