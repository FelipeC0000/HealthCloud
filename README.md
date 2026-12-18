# Health Cloud

A Garmin Connect IQ watch face for the **fēnix 7** (260 × 260 MIP display). It combines on-device metrics with selected Garmin Connect data delivered by a personal Cloudflare Worker.

Cloud data is **optional**. If no Worker is configured, the watch face shows only on-device data and makes no network requests.

Privacy policy: https://felipec0000.github.io/HealthCloud/privacy-policy

## Features

| Area | Metric | Source |
|---|---|---|
| Top | Body Battery arc with wake-up marker, battery days, stress, Sleep Score, sunrise/sunset | Device / Worker (Sleep Score) |
| Center | Time and date | Device |
| Left arc | Hydration intake and daily goal, filling bottom-up | Worker |
| Right arc | Weekly intensity minutes vs. Garmin goal | Device |
| Lower rows | VO2 max, training status, recovery time | Device |
| Sports row | Weekly running distance (km) | Device (complication) |
| Sports row | Weekly swimming distance (km) | Device (activity history) |
| Sports row | Weekly strength training time, elapsed (rest included) | Worker |
| Bottom arc | Steps and step goal | Device |

Weekly totals run from Monday to Sunday.

### Watch settings (Connect IQ app)

- **Worker URL** and **Health Cloud access key**: both are required to enable cloud data
- **Update interval**: 5 min (testing), 30 min, 1 h or 2 h
- **Colors**: one color for everything, or separate colors for time, date, values, icons and arcs. Icons can keep their original colors

## Architecture

```mermaid
flowchart LR
  G[Garmin Connect<br/>personal API] -->|cron every 30 min| W[Cloudflare Worker]
  W --> KV[(Workers KV)]
  F[fēnix 7 watch face] -->|HTTPS + x-healthcloud-key| W
  F -->|on device| N[Native metrics and<br/>activity history]
```

The Garmin API key stays in the Worker as a secret. The watch only stores its own access key.

## Repository layout

```
watchface/    Monkey C source, resources and manifest
cloudflare/   Cloudflare Worker (src/index.js) and Wrangler config
docs/         Privacy policy (GitHub Pages)
```

## Watch face setup

1. Install the Connect IQ SDK and the Monkey C extension for VS Code.
2. Generate **your own** developer key. Never commit it.
3. Open `watchface/` in VS Code and run it in the simulator (target: fēnix 7).
4. To use the cloud settings from the phone, install the face through Connect IQ (for example as a beta app). Sideloaded `.prg` files do not expose settings in the Connect IQ app.

## Worker setup

```bash
cd cloudflare
npm install
npx wrangler login
npx wrangler kv namespace create HEALTH_KV   # copy the id into wrangler.jsonc
npx wrangler secret put GARMIN_API_KEY
npx wrangler secret put WATCH_ACCESS_TOKEN
npx wrangler deploy
```

Secrets read by `src/index.js`:

- `GARMIN_API_KEY`: your Garmin Connect personal API key
- `WATCH_ACCESS_TOKEN`: a password you choose; the same value goes into the watch setting *Health Cloud access key*

Then enter your Worker URL (`https://<name>.<subdomain>.workers.dev`) and `WATCH_ACCESS_TOKEN` in the watch face settings.

### Endpoints

| Method | Path | Auth | Purpose |
|---|---|---|---|
| GET | `/health` | none | Liveness check |
| GET | `/v1/metrics` | `x-healthcloud-key` | Data for the watch |
| POST | `/v1/bootstrap` | `x-healthcloud-key` | Force an immediate refresh |

### Schedule

- The cron trigger runs at :00 and :30 (UTC).
- Hydration and weekly strength time refresh on every run.
- Sleep Score is checked from 04:00 to 12:00 local time and stops once the day's score is found.
- The time zone is set by the `TZ` constant in `src/index.js` (default `America/Sao_Paulo`).

## Security notes

- Keep the Garmin key only in Worker secrets.
- The watch access key can be extracted from a device. Treat it as low-privilege and rotate it if needed.
- The Worker does not log health values.

## Limitations

- The layout is designed for the fēnix 7 (260 × 260). Other models are not supported yet.
- Swimming distance only counts activities stored on the watch.
- Native Sleep Score (Connect IQ 6.0.2+) is not used, because the fēnix 7 runs Connect IQ 5.x.

## License

MIT. See [LICENSE](LICENSE).