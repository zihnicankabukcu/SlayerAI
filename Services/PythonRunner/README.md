# SLAYER AI Runner (Phase II)
Single-owner, optional Python 3.12 computation service with persistent SQLite queue.
It is not a hosted service until you run it on a dedicated trusted Linux machine or VM.
Requirements: Python 3.10+, Docker Engine (resource limits enabled), HTTPS reverse proxy or private HTTPS VPN. Use a dedicated, patched VM, ideally rootless Docker with working memory/CPU/PID limits. Container isolation is defense in depth, not an absolute security boundary. Do not expose Docker socket, credentials, personal files or the raw HTTP port. Only one runner process per host/database.

## Start
```sh
docker pull python:3.12-slim
export SLAYER_RUNNER_TOKEN="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
export SLAYER_RUNNER_DB="$HOME/.slayer-runner/jobs.db"
python3 server.py
```

The runner binds 127.0.0.1:8765 only. Configure your private HTTPS reverse proxy to forward to that address, with certificate validation, request size/rate limits and access limited to your device(s). Enter its HTTPS base URL and the token in Slayer AI Settings → Python sunucusu. The token stays in the device Keychain; don't put it in a chat or source control. Persist the token securely across restarts. Verify with a small print job.

Each job runs in an ephemeral network-disabled nonroot container with read-only root, 32 MiB temporary filesystem, 256 MiB memory, one CPU, 32 processes, 90-second execution limit and 64 KiB output. No user file mount, no API credentials, no dynamic dependency install. Only source provided after explicit approval is sent; pasted private data in the code goes to the server. Original code is erased on terminal transition; output remains until deleted. The queue survives app suspension and server restarts; interrupted running work is marked interrupted, not automatically rerun. Queued jobs resume if the machine is running. Cancellation marks a request and the worker terminates the container; confirmation is not an immediate kill guarantee. Stored job cap 200, one worker. Standard library only; trusted host operator may build a vetted image in a later release.

## Tests
```sh
python3 -m unittest -v
```
Queue and command construction tests do not execute Docker. Before real use, verify container runtime controls, timeout, output cap and cancellation on the actual host. The server must never be run with public unauthenticated access. Use HTTPS only, and never pass secrets as Python source.

### Delayed jobs

POST /v1/scheduled accepts the usual authenticated job payload plus delay_seconds as a decimal string from 1 through 604800. The delay starts on server acceptance. A queued job runs once at the first available worker slot after not_before (Unix seconds). Offline time can delay execution. The normal status and cancellation endpoints still apply. Restarting preserves queued work and marks interrupted runs without replaying them. Upgrade the service before using scheduled jobs. An older server will reject the new path. Drain or cancel delayed jobs before downgrading, since an older worker ignores not_before. The sandbox and execution timeout are unchanged.
