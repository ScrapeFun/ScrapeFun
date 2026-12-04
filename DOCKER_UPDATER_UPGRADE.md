# 旧版 Docker 更新器升级指南

[English](DOCKER_UPDATER_UPGRADE.en.md)

如果仍在运行 0.8.8 或 0.8.9 updater，请在宿主机先升级 updater，再从网页安装新版本。标准配置下，0.8.8 updater 从网页直接升级到 0.8.10 会在重建 app 前停止。使用自定义配置源或手动选择其他版本时，同样应走宿主机流程。

1. 暂停网页安装和外部自动升级任务。先确认原账号和媒体库正常，备份数据和部署配置。若已经进入初始化向导，请暂停初始化并保留旧数据目录与备份，先查明当前容器在用哪个数据库。见[备份与恢复](DOCKER_DATA_AND_BACKUP.md)。
2. 在 Docker 宿主机上打开终端，使用原来的 Docker context。准备同一 Compose 项目的项目名、项目目录、全部 Compose 文件、环境文件、profile 和插值变量，保持文件顺序。可通过 `docker inspect <app 容器名或 ID>` 查看 `com.docker.compose.project`、`com.docker.compose.project.working_dir` 和 `com.docker.compose.project.config_files`。
3. 使用以下命令下载并校验宿主机工具，使用官方 `0.8.10` updater 的固定镜像摘要。工具需要 Node.js 和可操作当前 Docker 项目的 Compose 命令。

下列路径、项目名和容器名仅供示例。按实际启动命令调整 `-f`、`--env-file`、`--profile` 和顺序。如果 updater 服务名称并非 `updater`，在工具参数的 `--` 之前添加 `--updater-service <服务名>`。

## Windows PowerShell

```powershell
$scriptPath = Join-Path (Get-Location).Path 'refresh-docker-updater.cjs'
Invoke-WebRequest 'https://raw.githubusercontent.com/ScrapeFun/ScrapeFun/006084e0ba61004e3a0e047deebdbdba2a31dcfd/scripts/updater/refresh-docker-updater.cjs' -OutFile $scriptPath
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $scriptPath).Hash.ToLowerInvariant() -ne '4a7819065bc15ea52c444ef3815a45337ae8f627d4967431cf0493555b5620e8') {
    throw 'The updater tool checksum does not match.'
}

$updaterImage = 'haoweil/scrapefun-updater@sha256:895c70041bb92e9254b3c3f35af83b891c91973b1428ac6858c96a69cc7e3a6c'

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

核对预览中的 app、项目和 updater 服务，确认后执行以下命令。

```powershell
node $scriptPath --app-container scrapefun --image $updaterImage --apply -- @scrapefunComposeArgs
```

## Linux

```bash
script_path="$PWD/refresh-docker-updater.cjs"
curl -fsSL https://raw.githubusercontent.com/ScrapeFun/ScrapeFun/006084e0ba61004e3a0e047deebdbdba2a31dcfd/scripts/updater/refresh-docker-updater.cjs -o "$script_path"
printf '%s  %s\n' '4a7819065bc15ea52c444ef3815a45337ae8f627d4967431cf0493555b5620e8' "$script_path" | sha256sum --check --status || exit 1

updater_image='haoweil/scrapefun-updater@sha256:895c70041bb92e9254b3c3f35af83b891c91973b1428ac6858c96a69cc7e3a6c'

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

核对预览中的 app、项目和 updater 服务，确认后执行以下命令。

```bash
node "$script_path" --app-container scrapefun --image "$updater_image" --apply -- "${scrapefun_compose_args[@]}"
```

## 应用后

工具只重建 updater，并核对 app 仍连着原数据。执行成功后，在原 Compose 部署使用的变量来源中把 `SCRAPETAB_UPDATER_IMAGE` 保存为同一固定镜像引用。登录网页核对账号和媒体库，再继续升级 Server。

若工具提示运行状态、构建版本或 Compose 配置不匹配，保留现有容器，先核实实际部署。若必须在新版 updater 可用前升级到 0.8.9，请根据[手动 Compose 更新说明](DOCKER_COMPOSE_DEPLOYMENT.md#更新与备份)从宿主机更新。使用原项目及原文件顺序，将 `SCRAPETAB_IMAGE` 固定为 `haoweil/scrapefun:0.8.9`，将 `SCRAPETAB_UPDATER_IMAGE` 固定为 `haoweil/scrapefun-updater:0.8.9`，并设置 `UPDATE_CURRENT_TAG=0.8.9`。重建前确认 Compose 中 `/app/data` 及子挂载的实际来源、类型与运行中容器一致，同时核对数据库路径。若无法确认，先保留当前版本。
