# Observatory travel fixture v0.1

The fixture implements the discovery, package, travel, session and lifecycle slice of the spatial worlds roadmap. Both processes are local and separately started. The Godot project has an explicit package registry local to the build. Its route policy allows the fixture's known relative sessions route, rejects redirects, bounds response size, and accepts only an explicit IPv4 loopback origin.

| Exchange | Behavior |
| --- | --- |
| `GET /.well-known/spatial-world.json` | Serves the protocol version, independent world ID, preinstalled package ID/version, entry IDs, relative session route, free admission and AI-free offer. Discovery leaves the host dormant. |
| `POST /v1/sessions` | Accepts `{"entryPoint":"main","packageVersion":"0.1.0"}`. Returns a pending session ID, bearer and lease interval. Pending sessions expire and count toward the four-session cap. |
| `POST /v1/sessions/{id}/commit` | Requires the session's bearer. The first accepted commit starts the shared feed. Repeating commit returns the current lease without extending it. |
| `POST /v1/sessions/{id}/heartbeat` | Requires a committed lease and the same bearer. Extends the lease and returns synthetic status. |
| `DELETE /v1/sessions/{id}` | Releases either phase. The same bearer can repeat a successful release during a bounded acknowledgement window. |
| `GET /health` | Shows host phase, pending and active counts, simulated feed connections, feed starts and observation counter. |

Pending and committed leases default to 30 seconds. The client schedules a heartbeat at most every 10 seconds, derives a conservative local deadline from each request's start time, and returns to school when that deadline expires. The simulated feed has a single timer, shared by every committed lease. Last departure starts a 60-second grace period, after which the runtime clears the observation counter and goes dormant. The gateway process remains reachable throughout.

Arrival commit and runtime health use separate fields, `phase` and `runtimePhase`. If a commit response is lost, the client rolls back and attempts a release. The lease bounds any orphaned remote session. The fixture doesn't retry preparation, which prevents an uncertain reservation from creating a second session.

Before deploying remotely, agree on authenticated admission, TLS and allowed origins, then add a committed-session event stream with initial snapshot, ordered deltas, and resync. Keep the bearer in the authorization header. A later manifest can advertise a separately negotiated world-hosted specialist while preserving AI-free admission and local return.
