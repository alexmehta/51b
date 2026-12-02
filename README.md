# 51B Bus Tracker

Lightweight native macOS Menu Bar and Corner/Desktop widget for tracking real-time AC Transit arrivals (`51B` by default, plus any mix of routes such as `51B, 27, 22` or all routes serving a stop).

## Screenshots

### Corner & Desktop Widget Modes
All three built-in display modes (**Standard**, **Minimal**, and **Expanded**) plus the clickable **Interactive Drawer** showing the next 3 upcoming arrivals per stop:

![Corner and Desktop Widget Modes](docs/screenshots/corner-modes.png)

### Menu Bar Live Countdown & Popover
Shows live urgency-colored countdowns right in your macOS Menu Bar alongside a quick-glance popover with upcoming departures, mode switcher, and settings shortcut:

![Menu Bar Popover](docs/screenshots/menubar-popover.png)

### Multi-Stop & Multi-Route Configuration
Track two directions by default (or add more stops), browse stops by route/direction or 5-digit Stop ID, and filter by single or multiple routes (`51B, 27, 22`):

![Stops and Routes Settings](docs/screenshots/settings-stops.png)

### Display, Placement & Walking-Time Urgency Colors
Choose between Menu Bar, Floating corner overlay, or Desktop-level widget placement, configure size/opacity/corner, and tune red/amber/dim walking-time thresholds:

![Display and Urgency Settings](docs/screenshots/settings-display.png)

---

## Features

- **Flexible Widget Surfaces**: Show live countdowns in the **Menu Bar**, as an **always-on-top corner HUD** across all Spaces, pinned to the **Desktop** layer behind windows, or both.
- **3 Display Modes**:
  - **Standard**: Stop labels + next bus (`Click` to expand next 3 departures).
  - **Minimal**: Arrows and countdown minutes only (`↑ 3m  ↓ 5m`).
  - **Expanded**: Next 3 arrivals per stop always visible inline.
- **Multi-Route & Multi-Stop Support**: Track `51B` alone, multiple buses (`51B, 27, 22`), or every route at a stop, with searchable live stop lookup.
- **Selectable Transit API Sources**:
  - **AC Transit Official API (Recommended)**: Batches up to 10 stops per request and supports low-latency 15–30s polling (`https://api.actransit.org/`).
  - **511.org SF Bay API**: Selectable alternative feed (`https://511.org/open-data/token`, default rate limit 60 requests/hour).
- **Walking-Time Urgency Colors**: Color-codes minutes as Urgent (red), Leave Soon (amber), Calm (green), or optional Too Close / Dim (gray).
- **Launch at Login**: Native `SMAppService` integration when installed in `/Applications`.

## Build & Run

```bash
bash scripts/build-app.sh
open "dist/51B Tracker.app"
```

To enable **Launch at Login**, drag `dist/51B Tracker.app` into `/Applications` and toggle **Launch at Login** under **Settings → General**.

## Running Unit Tests

```bash
swift test
```

*(If running in a restricted environment without writable Xcode cache paths, pass `--cache-path` / `--config-path` / `--security-path` and `CLANG_MODULE_CACHE_PATH` pointing to `/tmp`.)*
# 51b
# 51b
# 51b
