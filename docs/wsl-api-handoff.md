# WSL observatory API handoff

Updated 2026-12-04. The independent TypeScript API and specialist brain live at `/home/phlebas/code/helsinki-observartory-api` in WSL. The folder name includes the original spelling. Docker Compose runs the gateway on `127.0.0.1:8820`. Use `-Wsl` on the Windows launcher to select this gateway. The default launch uses the existing local fixture on port 8790.

From Windows PowerShell, check that localhost forwarding reaches the WSL service:

```powershell
Invoke-RestMethod http://127.0.0.1:8820/health
Invoke-RestMethod http://127.0.0.1:8820/.well-known/spatial-world.json
```

The Windows health check reaches the WSL gateway and discovery leaves it dormant. To restart the gateway, run `docker compose up --build -d --wait` in the WSL project. From the observatory folder in Windows PowerShell, run `.\scripts\run-godot.ps1 -Wsl`. The launcher prompts for the development admission token with masked input or uses `OBS_ADMISSION_TOKEN` if it is already set. See [the launch instructions](../README.md).

## What the Windows client adapts

Changing the gateway URL alone leaves several contract mismatches with the [local fixture](fixture-contract.md).

| Area | WSL API on port 8820 |
| --- | --- |
| Discovery | `GET /.well-known/spatial-world.json` returns protocol `0.1`, world and package ID `helsinki-transportation-observatory`, package version `0.1.0`, entry `main`, and intelligence provider `world-hosted`. That identity maps to the installed observatory room. |
| Prepare | `POST /v1/sessions` takes the development admission bearer and JSON `{"packageId":"helsinki-transportation-observatory","packageVersion":"0.1.0","entryPoint":"main"}`. The 201 receipt carries `sessionId`, `token`, `leaseSeconds`, and `heartbeatSeconds`. The fixture expects a `phase` and milliseconds. |
| Commit | `POST /v1/sessions/{id}/commit` with the session bearer returns `{"state":"active","leaseSeconds":30}`. The client checks the active state and starts the local lease and stream. Retrying commit does not renew the lease. |
| Heartbeat and leave | `POST /v1/sessions/{id}/heartbeat` returns `leaseSeconds`, without a runtime snapshot. Renew every 10 seconds. `DELETE /v1/sessions/{id}` releases a pending or active lease. Keep local rollback and return independent of the server. |
| Transport events | After commit, open `ws://127.0.0.1:8820/v1/events` with `Authorization: Bearer <session token>` and `X-Session-Id`. The socket begins with `transport.snapshot`, followed by ordered `transport.delta` and runtime updates. Reconnect for a fresh snapshot after a gap. Each session has one receiving socket. |
| Vehicle and route | The Windows client gets the demo tram from the stream and reads `GET /v1/journeys/demo-journey/shape` with the same session headers. Longitude/latitude is projected onto the offline map. `GET /v1/vehicles/demo-tram` is available for future vehicle details. |
| Specialist (future client work) | With the socket open, `POST /v1/agent/turns` with the same headers and JSON `{"text":"What route is selected?","selectedVehicleId":"demo-tram"}`. Selection is optional. The 202 response carries a `turnId`. Correlate with private `agent.started` and terminal `agent.completed`, `agent.failed`, or `agent.cancelled` events, which may arrive before the HTTP receipt. Cancel with `POST /v1/agent/turns/{id}/cancel`. |

Events carry `version`, `worldId`, `sessionId`, `type`, `seq`, `timestamp`, and `payload`. The envelope sequence belongs to the session. The transport payload's `epoch` and `transportSeq` describe the shared feed. Keep bearer tokens in headers. The development API rejects requests bearing an `Origin` header and expects JSON requests with Content-Length.

## Verified and pending

- The WSL integration test verified passive discovery and preparation, incompatible package rejection, shared feed, private specialist output, reentry and dormancy. The Windows Godot smoke test passed against the actual WSL gateway. It exercised discovery, authenticated prepare and commit, receiving the tram and journey shape, lease renewal, and local return. To rerun it from Windows, use `.\scripts\run-godot.ps1 -Check Wsl`.
- The specialist defaults to an offline mock and returns text. An optional OpenAI-compatible provider can be configured with a dedicated model credential. Real inference, voice playback, gestures and model-generated map actions are pending.
- The tram and scheduled route are synthetic. The Windows client now ships [real central Helsinki street and footprint data](map-data.md). Elevation, measured building heights, live HSL positions, GTFS schedules and disruptions remain unwired. The intended sequencing is in the [observatory plan](../../helsinki-observatory-plan.md).
