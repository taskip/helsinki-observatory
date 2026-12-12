# Helsinki Transportation Observatory

A standalone Godot desktop travel prototype with a 3D table map of central Helsinki. Start in a school stand-in, travel to the observatory on either the local fixture or the independent WSL gateway, then return locally even if the gateway goes offline. The table uses City of Helsinki streets and building footprints with a separate synthetic transit overlay.

## Run the prototype

Use PowerShell 7, Node.js 24.12 or newer, and the Windows Godot console executable. The launcher follows the fresh `vr-tutor-godot` project's conventions. It resolves Godot from `-GodotPath`, `GODOT_EXE`, `config/tools.local.json`, or `godot` on PATH, in that order. On a new machine, copy `config/tools.example.json` to the ignored `config/tools.local.json` and set `godot` to the console executable. The reviewed version matches the school build in `config/tooling.json`. [School launcher reference](<C:/Users/phlebas/Documents/godot/vr-tutor/scripts/run-godot.ps1>)

In the first terminal, start the gateway.

```powershell
node service/gateway.ts
```

In the second terminal, run the launcher from the observatory directory. It opens the first-person desktop game with OpenXR disabled. For a headset, see [Run in VR](#run-in-vr).

```powershell
.\scripts\run-godot.ps1
```

Walk to the **Helsinki Observatory** door, aim at it, and press **E** to open it. Walk through or click the **Travel** panel beside the door. Inside, the table is walk-through, so you can step into the map. The **MAP** panel on the back wall, right of the return door, toggles **Infra** (bridges and rail from OpenStreetMap), **Buildings** and **Markers**. Its **Floor map** switch removes the table and lays the map across the floor from side wall to side wall, where you can walk over the terrain. Press it again, now labelled **Table map**, to bring the table back. Return through the marked door or choose **Return to school** in the Tab menu. To test offline return, stop the gateway after arriving and use either return route. To test failed discovery, try visiting again with the gateway stopped.

| Input | Action |
| --- | --- |
| W A S D | Walk |
| Shift (hold) | Run |
| Mouse | Look while the cursor is captured |
| Left click | Press the panel under the crosshair, or recapture a released cursor |
| E | Open or close the door under the crosshair |
| Tab | Open or close the HUD menu. Opening it frees the cursor and pauses movement. |
| Esc | Close the menu or release the cursor during play |
| Shift+Esc | Quit |

Movable furniture, lesson hand-raising, and push-to-talk are outside the current observatory fixture.

## Run in VR

Start Quest Link or Air Link so the Oculus OpenXR runtime has a headset, then add `-Vr`. It combines with `-Wsl` and `-GatewayPort`.

```powershell
.\scripts\run-godot.ps1 -Vr
```

The VR rig uses the same vendored Godot XR Tools 4.5.1 player as the school, with the same OpenXR action map and controller layout. If OpenXR cannot start, for example when Link is not connected, the app logs a warning and opens in desktop mode. Starting the project from the Godot editor also tries VR first, as the school does.

| Controller | Action |
| --- | --- |
| Left stick | Walk |
| Right stick | Snap turn 30° |
| Trigger on a door | Open or close it |
| Trigger on a panel | Press **Travel**, **Infra**, **Buildings**, **Markers**, **Floor map** or **Return** |
| B or Y | Return to school at once, even while arriving |

Fades and travel status appear in the headset, with the status shown for a few seconds after it changes. Walk-through crossing works as on the desktop once a door is open.

While the gateway is running, `Invoke-RestMethod http://127.0.0.1:8790/health` shows session and mock feed counts. With default settings the final visitor's departure puts the host into `DRAINING`, and the feed stops after 60 seconds. A new arrival during the grace period reuses the same feed. To change the port, set `OBSERVATORY_PORT` in the gateway terminal and pass the same number as `-GatewayPort` to the launcher.

## Use the independent WSL gateway

With the WSL gateway running on port 8820, launch with `-Wsl`. The development admission token comes from `OBS_ADMISSION_TOKEN` in the launch environment, or else from an `OBS_ADMISSION_TOKEN=` line in the ignored `.env` file in the project root. The client also reads that file when started from the Godot editor, but exported builds do not. Without either, the launcher prompts with masked input. A loaded or prompted token is held in the launch environment and cleared on exit. This mode connects directly to WSL.

```powershell
.\scripts\run-godot.ps1 -Wsl
```

The WSL client receives the mock tram over WebSocket and overlays the mock journey shape. The map is packaged locally in both modes. See the [WSL handoff](docs/wsl-api-handoff.md) and [map source and rebuild instructions](docs/map-data.md).

## First external Spatial Worlds destination

The installable content is the [Helsinki world package](worlds/helsinki/observatory.tscn) and its sibling scripts and assets. The standalone app exercises the gateway and travel sequence for development. In Spatial Worlds, the existing School Godot project provides the rig, locomotion, input and return handling. School desktop and XR pointers can activate the package's controls through the same pointer event. [School integration and package interface](docs/school-transition.md)

## Verify

```powershell
.\scripts\run-godot.ps1 -Check Startup
.\scripts\run-godot.ps1 -Check Fixture
.\scripts\run-godot.ps1 -Check Wsl
```

The project enables OpenXR like the school, so run any headless Godot command with `--xr-mode off`. The launcher and the fixture suite already do. The checks pin the reviewed Godot version and isolate Godot application data under `.local`. **Startup** opens and closes the desktop project headlessly. The project uses Jolt physics like the school. **Fixture** relocates the package into a blank Godot host with the school's renderer and physics settings, then exercises the standalone client and the XR Tools rig against temporary loopback gateways. The rig test runs without a headset. **Wsl** requires the running WSL gateway and development token. It checks the mock tram, route, renewal, and return without sending a specialist request.

The table uses real street, footprint and 10 m terrain data, with building heights from register floor counts. The view through the windows is a generic city. The gateway connections are loopback-only. Headset acceptance, remote hosting, detailed terrain, live HSL feeds, and Godot specialist controls are later milestones. See [the school transition plan](docs/school-transition.md) and [fixture contract](docs/fixture-contract.md).
