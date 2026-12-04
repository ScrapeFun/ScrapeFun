# Upgrade an older Docker updater

[简体中文](DOCKER_UPDATER_UPGRADE.md)

If your deployment is running the 0.8.8 updater, or is running the 0.8.9 updater with a Windows drive mounted in Docker Desktop, refresh the updater on the host before installing a server update from the web interface. With the default configuration, a direct web upgrade from the 0.8.8 updater to 0.8.10 stops before replacing the app container. Use the host procedure for custom configuration sources and manually selected versions as well.

1. Pause web installs and external scheduled upgrades. Confirm you can still sign in and see your media libraries, then back up the data and deployment configuration. If the setup wizard has already appeared, pause setup, keep the original data directory and backups, and identify the database in use. See [backup and recovery](DOCKER_DATA_AND_BACKUP.en.md).
2. Open a terminal on the Docker host with the original Docker context. Preserve the project's name, project directory, Compose files and their order, environment files, profiles, and interpolation variables. Use `docker inspect <app container name or ID>` to check `com.docker.compose.project`, `com.docker.compose.project.working_dir`, and `com.docker.compose.project.config_files`.
3. Use the commands below to download and verify the host tool and resolve the official updater's `0.8.10` tag to its fixed digest. The tool requires Node.js and a Docker Compose command with access to the running project.

The paths, project name, and container name below are examples. Match the original `-f`, `--env-file`, and `--profile` arguments and their order. If the updater service uses a name other than `updater`, add `--updater-service <service name>` before the tool's `--` separator.

## Windows PowerShell

```powershell
$scriptPath = Join-Path (Get-Location).Path 'refresh-docker-updater.cjs'
Invoke-WebRequest 'https://raw.githubusercontent.com/ScrapeFun/ScrapeFun/main/scripts/updater/refresh-docker-updater.cjs' -OutFile $scriptPath
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $scriptPath).Hash.ToLowerInvariant() -ne '4a7819065bc15ea52c444ef3815a45337ae8f627d4967431cf0493555b5620e8') {
    throw 'The updater tool checksum does not match.'
}

$manifest = docker buildx imagetools inspect haoweil/scrapefun-updater:0.8.10
if ($LASTEXITCODE -ne 0) { throw 'Could not inspect updater 0.8.10.' }
$digestLine = $manifest | Select-String '^Digest:\s+(sha256:[0-9a-f]{64})\s*$' | Select-Object -First 1
if (-not $digestLine) { throw 'No updater digest found.' }
$updaterImage = "haoweil/scrapefun-updater@$($digestLine.Matches[0].Groups[1].Value)"

$projectDir = 'C:\ScrapeFun'
$scrapefunComposeArgs = @(
    '-p', 'scrapefun',
    '--project-directory', $projectDir,
    '-f', (Join-Path $projectDir 'docker-compose.remote.yml'),
    '-f', (Join-Path $projectDir 'gpu.override.yml'),
    '--env-file', (Join-Path $projectDir 'server.env'),
    '--env-file', (Join-Path $projectDir '.env'),
    '--env-file', (Join-Path $projectDir '.updater.env')
)
node $scriptPath --app-container scrapefun --image $updaterImage -- @scrapefunComposeArgs
```

Check the app, project and updater service in the preview, then apply the change.

```powershell
node $scriptPath --app-container scrapefun --image $updaterImage --apply -- @scrapefunComposeArgs
```

## Linux

```bash
script_path="$PWD/refresh-docker-updater.cjs"
curl -fsSL https://raw.githubusercontent.com/ScrapeFun/ScrapeFun/main/scripts/updater/refresh-docker-updater.cjs -o "$script_path"
printf '%s  %s\n' '4a7819065bc15ea52c444ef3815a45337ae8f627d4967431cf0493555b5620e8' "$script_path" | sha256sum --check --status || exit 1

manifest="$(docker buildx imagetools inspect haoweil/scrapefun-updater:0.8.10)" || exit 1
digest="$(printf '%s\n' "$manifest" | awk '/^Digest:/ {print $2; exit}')"
[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || exit 1
updater_image="haoweil/scrapefun-updater@$digest"

project_dir="$HOME/scrapefun"
scrapefun_compose_args=(
  -p scrapefun
  --project-directory "$project_dir"
  -f "$project_dir/docker-compose.remote.yml"
  -f "$project_dir/gpu.override.yml"
  --env-file "$project_dir/server.env"
  --env-file "$project_dir/.env"
  --env-file "$project_dir/.updater.env"
)
node "$script_path" --app-container scrapefun --image "$updater_image" -- "${scrapefun_compose_args[@]}"
```

Check the app, project and updater service in the preview, then apply the change.

```bash
node "$script_path" --app-container scrapefun --image "$updater_image" --apply -- "${scrapefun_compose_args[@]}"
```

## After applying

The tool recreates only the updater and checks that the app is still using its original data mounts. After it succeeds, persist the same `SCRAPETAB_UPDATER_IMAGE` digest reference in the configuration your Compose deployment already uses. Sign in, check the existing media libraries, then proceed with the server upgrade.

If the tool reports a mismatch in the running services, image version, or Compose settings, keep the existing containers while you confirm the deployment. If you must upgrade to 0.8.9 before the fixed updater is available, follow the [manual Compose update procedure](DOCKER_COMPOSE_DEPLOYMENT.en.md#updates-and-backups) on the host. Keep the original project and file order. Set `SCRAPETAB_IMAGE=haoweil/scrapefun:0.8.9`, `SCRAPETAB_UPDATER_IMAGE=haoweil/scrapefun-updater:0.8.9`, and `UPDATE_CURRENT_TAG=0.8.9`. Confirm the actual sources and types of `/app/data` and its nested mounts match the running container. Verify the database path before recreating anything. Keep the current version if you cannot confirm the configuration.
