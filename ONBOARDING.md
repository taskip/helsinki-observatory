# Factory onboarding

## Enrollment

- Status — Blocked on a Git upstream for the Windows project.
- Source — Choose the upstream and branch for the Godot client and world package. The independently deployed TypeScript gateway is in WSL under `~/code/helsinki-observartory-api`. See the [WSL handoff](docs/wsl-api-handoff.md).

## Verification

Use PowerShell 7, Node 24.12+ and the native Godot console version pinned in [`config/tooling.json`](config/tooling.json). Use the two local checks as the default Windows profile. Keep `-Check Wsl` as a separate integration run against port 8820 with private development configuration.

```powershell
.\scripts\run-godot.ps1 -Check Startup
.\scripts\run-godot.ps1 -Check Fixture
```
