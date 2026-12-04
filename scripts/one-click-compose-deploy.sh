#!/bin/bash

set -euo pipefail

# Execute only after the complete script has arrived through curl | bash.
main() {
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ACTION="deploy"
MIGRATE_LEGACY_DATA=0

POSITIONAL_ARGS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --migrate-data-root) MIGRATE_LEGACY_DATA=1; shift ;;
    --port)
      [[ $# -ge 2 && -n "$2" ]] || { echo 'Error: --port requires a value' >&2; exit 1; }
      APP_HOST_PORT="$2"; shift 2 ;;
    --port=*)
      APP_HOST_PORT="${1#*=}"
      [[ -n "$APP_HOST_PORT" ]] || { echo 'Error: --port requires a value' >&2; exit 1; }
      shift ;;
    *) POSITIONAL_ARGS+=("$1"); shift ;;
  esac
done
set -- ${POSITIONAL_ARGS[@]+"${POSITIONAL_ARGS[@]}"}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  ACTION="$1"
fi

CHANNEL=""
DEPLOY_DIR="${HOME}/scrapefun"
if [[ "${ACTION}" == "-h" || "${ACTION}" == "--help" ]]; then
  :
elif [[ "${1:-}" == "stable" || "${1:-}" == "beta" ]]; then
  CHANNEL="$1"
  DEPLOY_DIR="${2:-${DEPLOY_DIR}}"
elif [[ -n "${1:-}" ]]; then
  DEPLOY_DIR="$1"
fi
if [[ "$DEPLOY_DIR" != /* ]]; then DEPLOY_DIR="$PWD/$DEPLOY_DIR"; fi

COMPOSE_SOURCE="${ROOT_DIR}/docker-compose.remote.yml"
if [[ "$(basename "$SCRIPT_DIR")" == operations && -f "$SCRIPT_DIR/docker-compose.template.yml" ]]; then
  COMPOSE_SOURCE="$SCRIPT_DIR/docker-compose.template.yml"
fi
COMPOSE_TARGET="${DEPLOY_DIR}/docker-compose.remote.yml"
SERVER_ENV_FILE="${DEPLOY_DIR}/server.env"
UPDATER_ENV_FILE="${DEPLOY_DIR}/.updater.env"
LEGACY_ENV_FILE="${DEPLOY_DIR}/.env"
DEFAULT_DATA_DIR="${HOME}/scrapefun-data"
REPOSITORY="${REPOSITORY:-haoweil/scrapefun}"
IMAGE_REPOSITORIES="${IMAGE_REPOSITORIES:-$REPOSITORY}"
IMAGE_BUNDLE_REPOSITORY="${IMAGE_BUNDLE_REPOSITORY:-$REPOSITORY}"
IMAGE_BUNDLE_BASE_URL="${IMAGE_BUNDLE_BASE_URL:-https://github.com/ScrapeFun/scrapefun-server-macos/releases/latest/download}"
IMAGE_BUNDLE_URL="${IMAGE_BUNDLE_URL:-}"
SCRAPEFUN_SKIP_IMAGE_BUNDLE="${SCRAPEFUN_SKIP_IMAGE_BUNDLE:-0}"
GITHUB_REPO="${GITHUB_REPO:-ScrapeFun/ScrapeFun}"
GITHUB_BRANCH="${GITHUB_BRANCH:-main}"
COMPOSE_URL="${COMPOSE_URL:-https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/docker-compose.remote.yml}"
COMPOSE_API_URL="${COMPOSE_API_URL:-https://api.github.com/repos/${GITHUB_REPO}/contents/docker-compose.remote.yml?ref=${GITHUB_BRANCH}}"
OPERATIONS_DIR="${DEPLOY_DIR}/operations"
APP_HOST_PORT="${APP_HOST_PORT:-}"
SCRAPEFUN_DATA_DIR="${SCRAPEFUN_DATA_DIR:-}"
NVIDIA_VISIBLE_DEVICES_WAS_SET="${NVIDIA_VISIBLE_DEVICES+x}"
NVIDIA_DRIVER_CAPABILITIES_WAS_SET="${NVIDIA_DRIVER_CAPABILITIES+x}"
SCRAPEFUN_DRI_DEVICE_WAS_SET="${SCRAPEFUN_DRI_DEVICE+x}"
SCRAPEFUN_GPU_MODE="${SCRAPEFUN_GPU_MODE:-}"
SCRAPEFUN_GPU_MODE_REQUESTED="${SCRAPEFUN_GPU_MODE_REQUESTED:-}"
SCRAPEFUN_DRI_DEVICE="${SCRAPEFUN_DRI_DEVICE:-}"
NVIDIA_VISIBLE_DEVICES="${NVIDIA_VISIBLE_DEVICES:-all}"
NVIDIA_DRIVER_CAPABILITIES="${NVIDIA_DRIVER_CAPABILITIES:-compute,utility,video,graphics}"
SCRAPEFUN_WSL_VULKAN_PREFIX="${SCRAPEFUN_WSL_VULKAN_PREFIX:-}"
SCRAPEFUN_WSL_GPU_ADAPTER="${SCRAPEFUN_WSL_GPU_ADAPTER:-}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

usage() {
  cat <<EOF
Usage:
  ./scripts/one-click-compose-deploy.sh [stable|beta] [deploy_dir] [--port PORT]

Examples:
  ./scripts/one-click-compose-deploy.sh
  ./scripts/one-click-compose-deploy.sh beta
  ./scripts/one-click-compose-deploy.sh stable /opt/scrapefun
  ./scripts/one-click-compose-deploy.sh stable /opt/scrapefun --port 18096

Environment variables:
  APP_HOST_PORT           Host port (1-65535, default: 8096).
                           --port overrides this value and the saved port.
  IMAGE_REPOSITORIES       Space or comma separated image repositories to try.
                           Example: "haoweil/scrapefun registry.example.com/scrapefun"
  IMAGE_BUNDLE_BASE_URL    Base URL for GitHub Release docker load bundles.
  IMAGE_BUNDLE_URL         Exact docker load bundle URL. Overrides IMAGE_BUNDLE_BASE_URL.
  SCRAPEFUN_SKIP_IMAGE_BUNDLE=1
                           Disable offline bundle fallback.
  SCRAPEFUN_GPU_MODE       GPU passthrough mode for video decode/transcode and image processing.
                           Options:
                             auto    test available NVIDIA, DRI or WSL2 GPU paths; otherwise use CPU
                             none    no GPU passthrough
                             dri     Intel / AMD / most NAS via one DRI render node
                             amd     deprecated alias for dri (does not expose /dev/kfd)
                             nvidia  NVIDIA Container Toolkit or Docker Desktop with WSL2
                             wsl     WSL2 /dev/dxg with isolated Vulkan for comic enhancement
  SCRAPEFUN_DRI_DEVICE     DRI render node, for example /dev/dri/renderD128.
                           Use 'all' only when a NAS requires the complete /dev/dri directory.
  NVIDIA_VISIBLE_DEVICES   NVIDIA device index/UUID list (default: all).
  NVIDIA_DRIVER_CAPABILITIES
                           Include compute,video for video and graphics for Vulkan (default: compute,utility,video,graphics).
  --migrate-data-root      Allow an explicit migration to another data location.
                           Legacy child mounts in the same data root are
                           upgraded automatically without copying mounted data.

Notes:
  - default port is 8096
  - new deployments auto-detect GPU passthrough; set SCRAPEFUN_GPU_MODE=none to disable it
  - script preserves existing channel, host port, data dir, and GPU selection on updates
  - if docker pull fails, the script will try an arch-matched offline image bundle
EOF
}

if [[ "${ACTION}" == "-h" || "${ACTION}" == "--help" || "${CHANNEL}" == "-h" || "${CHANNEL}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ -n "${CHANNEL}" && "${CHANNEL}" != "stable" && "${CHANNEL}" != "beta" ]]; then
  echo -e "${RED}Error: channel must be 'stable' or 'beta'.${NC}"
  usage
  exit 1
fi

read_env_value() {
  local key="$1"
  local file="$2"

  if [[ ! -f "${file}" ]]; then
    return
  fi

  local value
  value="$(sed -n "s/^${key}=//p" "${file}" | tail -n 1)"
  value="${value%$'\r'}"
  if [[ "$value" == \"*\" || "$value" == \'*\' ]]; then value="${value:1:${#value}-2}"; fi
  printf '%s\n' "$value"
}

validate_app_host_port() {
  if [[ ! "$APP_HOST_PORT" =~ ^[0-9]{1,5}$ ]] || (( 10#$APP_HOST_PORT < 1 || 10#$APP_HOST_PORT > 65535 )); then
    echo 'Error: port must be a number between 1 and 65535.' >&2
    exit 1
  fi
  APP_HOST_PORT="$((10#$APP_HOST_PORT))"
}

# Reject explicit invalid ports before creating files or querying Docker.
if [[ -n "$APP_HOST_PORT" ]]; then validate_app_host_port; fi

machine="$(uname -m)"
case "$machine" in
  x86_64|amd64) ;;
  *) echo "Error: ScrapeFun Docker images support only linux/amd64 (host: $machine)." >&2; exit 1 ;;
esac

print_permission_help() {
  local path="$1"
  local chown_paths="${DEPLOY_DIR}"

  if [[ -n "${SCRAPEFUN_DATA_DIR:-}" ]]; then
    chown_paths="${chown_paths} ${SCRAPEFUN_DATA_DIR}"
  fi

  echo -e "${RED}Error: cannot write ${path}.${NC}"
  echo -e "${RED}The deployment directory may be owned by root from an earlier sudo run.${NC}"
  echo -e "Fix permissions, then run this script again:"
  echo -e "  ${YELLOW}sudo chown -R $(id -u):$(id -g) ${chown_paths}${NC}"
}

upsert_env_value() {
  local key="$1"
  local value="$2"
  local file="$3"
  local current_value
  current_value="$(read_env_value "${key}" "${file}")"

  if [[ "${current_value}" == "${value}" ]]; then
    return
  fi

  if [[ ! -w "${file}" ]]; then
    print_permission_help "${file}"
    exit 1
  fi

  if grep -q "^${key}=" "${file}"; then
    local escaped_value
    escaped_value="$(printf '%s' "${value}" | sed 's/[&/\]/\\&/g')"
    sed -i.bak "s/^${key}=.*/${key}=${escaped_value}/" "${file}"
    rm -f "${file}.bak"
  else
    printf '%s=%s\n' "${key}" "${value}" >> "${file}"
  fi
}

resolve_channel() {
  if [[ -n "${CHANNEL}" ]]; then
    return
  fi

  if [[ -f "${UPDATER_ENV_FILE}" ]]; then
    local saved_channel
    saved_channel="$(read_env_value UPDATE_DEFAULT_CHANNEL "$UPDATER_ENV_FILE")"
    if [[ "$saved_channel" == stable || "$saved_channel" == beta ]]; then CHANNEL="$saved_channel"; return; fi
    local existing_tag
    existing_tag="$(read_env_value "UPDATE_CURRENT_TAG" "${UPDATER_ENV_FILE}")"
    if [[ "${existing_tag}" == "beta" ]]; then
      CHANNEL="beta"
      return
    fi
  fi

  CHANNEL="stable"
}

replace_file_if_changed() {
  local tmp_file="$1"
  local target_file="$2"

  if [[ -f "${target_file}" ]] && cmp -s "${tmp_file}" "${target_file}"; then
    rm -f "${tmp_file}"
    return
  fi

  if ! mv "${tmp_file}" "${target_file}" 2>/dev/null; then
    rm -f "${tmp_file}"
    print_permission_help "${target_file}"
    exit 1
  fi
}

create_deploy_tmp_file() {
  local prefix="$1"
  local tmp_file

  tmp_file="$(mktemp "${TMPDIR:-/tmp}/${prefix}.XXXXXX")" || {
    echo -e "${RED}Error: failed to create a temporary file.${NC}"
    exit 1
  }

  printf '%s\n' "${tmp_file}"
}

download_file() {
  local url="$1"
  local target="$2"

  if command -v curl >/dev/null 2>&1; then
    curl -fL "${url}" -o "${target}"
    return
  fi

  if command -v wget >/dev/null 2>&1; then
    wget -O "${target}" "${url}"
    return
  fi

  echo -e "${RED}Error: curl or wget is required to download ${url}.${NC}"
  exit 1
}

if ! command -v docker >/dev/null 2>&1; then
  echo -e "${RED}Error: docker is not installed.${NC}"
  exit 1
fi

if ! docker info >/dev/null 2>&1; then
  echo -e "${RED}Error: docker is not running.${NC}"
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo -e "${RED}Error: docker compose is not available.${NC}"
  exit 1
fi

mkdir -p "${DEPLOY_DIR}"
if ! command -v flock >/dev/null 2>&1; then
  echo 'Error: flock is required for safe Docker deployment. Install util-linux or enable the BusyBox flock command.' >&2
  exit 1
fi
exec 8<"${DEPLOY_DIR}"
if ! flock -n 8; then
  echo 'Error: another Docker deployment operation is running, or this filesystem does not support flock.' >&2
  exit 1
fi
if [[ -f "${COMPOSE_TARGET}" || -f "${UPDATER_ENV_FILE}" ]]; then
  ACTION="update"
fi
resolve_channel

download_compose() {
  local tmp_file
  tmp_file="$(create_deploy_tmp_file ".docker-compose.remote.yml.tmp")"

  if [[ -f "${COMPOSE_SOURCE}" ]]; then
    cp "${COMPOSE_SOURCE}" "${tmp_file}" || {
      rm -f "${tmp_file}"
      print_permission_help "${DEPLOY_DIR}"
      exit 1
    }
    replace_file_if_changed "${tmp_file}" "${COMPOSE_TARGET}"
    return
  fi

  if command -v curl >/dev/null 2>&1; then
    if curl -fsSL "${COMPOSE_URL}" -o "${tmp_file}"; then
      replace_file_if_changed "${tmp_file}" "${COMPOSE_TARGET}"
      return
    fi
    rm -f "${tmp_file}"
  elif command -v wget >/dev/null 2>&1; then
    if wget -qO "${tmp_file}" "${COMPOSE_URL}"; then
      replace_file_if_changed "${tmp_file}" "${COMPOSE_TARGET}"
      return
    fi
    rm -f "${tmp_file}"
  fi

  if command -v python3 >/dev/null 2>&1; then
    if python3 - "${COMPOSE_API_URL}" "${tmp_file}" <<'PY'
import base64
import json
import sys
import urllib.request

url = sys.argv[1]
target = sys.argv[2]

with urllib.request.urlopen(url) as response:
    payload = json.load(response)

content = base64.b64decode(payload["content"])
with open(target, "wb") as file:
    file.write(content)
PY
    then
      replace_file_if_changed "${tmp_file}" "${COMPOSE_TARGET}"
      return
    fi
    rm -f "${tmp_file}"
  fi

  echo -e "${RED}Error: failed to download docker-compose.remote.yml from GitHub.${NC}"
  echo -e "${RED}Tried raw URL: ${COMPOSE_URL}${NC}"
  echo -e "${RED}Tried API URL: ${COMPOSE_API_URL}${NC}"
  echo -e "${RED}Install curl, wget, or python3 and try again.${NC}"
  exit 1
}

install_operation_scripts() {
  local operation_file
  mkdir -p "${OPERATIONS_DIR}"
  # Keep a pristine template for installed updates. The deployment's rendered
  # Compose file no longer contains the GPU marker and cannot be reused as input.
  cp "${COMPOSE_TARGET}" "${OPERATIONS_DIR}/docker-compose.template.yml"
  if [[ -f "$ROOT_DIR/scripts/updater/migrate-data-root.cjs" ]]; then
    cp "$ROOT_DIR/scripts/updater/migrate-data-root.cjs" "$OPERATIONS_DIR/migrate-data-root.cjs"
  else
    download_file "https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/scripts/updater/migrate-data-root.cjs" "$OPERATIONS_DIR/migrate-data-root.cjs"
  fi
  for operation_file in \
    docker-operations-common.sh \
    migrate-docker-data-root.sh \
    backup-docker.sh \
    restore-docker.sh \
    prune-docker-backups.sh \
    drill-docker-backup.sh \
    install-docker-backup-timer.sh \
    scrapefun.sh; do
    local tmp_file
    tmp_file="$(create_deploy_tmp_file ".${operation_file}.tmp")"
    if [[ -f "${ROOT_DIR}/scripts/operations/${operation_file}" ]]; then
      cp "${ROOT_DIR}/scripts/operations/${operation_file}" "${tmp_file}"
    else
      download_file \
        "https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/scripts/operations/${operation_file}" \
        "${tmp_file}"
    fi
    chmod 755 "${tmp_file}"
    replace_file_if_changed "${tmp_file}" "${OPERATIONS_DIR}/${operation_file}"
    chmod 755 "${OPERATIONS_DIR}/${operation_file}"
  done
  cp "${OPERATIONS_DIR}/scrapefun.sh" "${DEPLOY_DIR}/scrapefun"
  chmod 755 "${DEPLOY_DIR}/scrapefun"
  local deploy_script_tmp
  deploy_script_tmp="$(create_deploy_tmp_file '.one-click-compose-deploy.sh.tmp')"
  if [[ -f "${ROOT_DIR}/scripts/one-click-compose-deploy.sh" ]]; then
    cp "${ROOT_DIR}/scripts/one-click-compose-deploy.sh" "$deploy_script_tmp"
  else
    download_file "https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/scripts/one-click-compose-deploy.sh" "$deploy_script_tmp"
  fi
  replace_file_if_changed "$deploy_script_tmp" "${OPERATIONS_DIR}/one-click-compose-deploy.sh"
  chmod 755 "${OPERATIONS_DIR}/one-click-compose-deploy.sh"
  for operation_file in ensure-comic-gpu-environment.sh setup-wsl-comic-gpu.sh; do
    if [[ -f "${SCRIPT_DIR}/${operation_file}" ]]; then
      cp "${SCRIPT_DIR}/${operation_file}" "${OPERATIONS_DIR}/${operation_file}"
    else
      download_file "https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/scripts/${operation_file}" "${OPERATIONS_DIR}/${operation_file}"
    fi
    chmod 755 "${OPERATIONS_DIR}/${operation_file}"
  done
}

render_compose_with_gpu_mode() {
  local tmp_file
  local marker_found=0
  local wsl_markers=0
  tmp_file="$(create_deploy_tmp_file ".docker-compose.remote.rendered.yml.tmp")"

  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%$'\r'}"
    if [[ "${line}" == "    # __APP_GPU_BLOCK__" ]]; then
      marker_found=1
      case "${SCRAPEFUN_GPU_MODE}" in
        none)
          printf '%s\n' "    # GPU passthrough disabled" >> "${tmp_file}"
          ;;
        dri)
          if [[ "${SCRAPEFUN_DRI_DEVICE}" == "all" ]]; then
            cat >> "${tmp_file}" <<'EOF'
    devices:
      - /dev/dri:/dev/dri
EOF
          else
            cat >> "${tmp_file}" <<EOF
    devices:
      - ${SCRAPEFUN_DRI_DEVICE}:${SCRAPEFUN_DRI_DEVICE}
EOF
          fi
          ;;
        nvidia)
          cat >> "${tmp_file}" <<'EOF'
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              capabilities: [gpu]
EOF
          if [[ "$NVIDIA_VISIBLE_DEVICES" == all ]]; then
            printf '%s\n' '              count: all' >> "$tmp_file"
          else
            local -a nvidia_ids
            IFS=, read -r -a nvidia_ids <<< "$NVIDIA_VISIBLE_DEVICES"
            printf '%s\n' '              device_ids:' >> "$tmp_file"
            printf '                - "%s"\n' "${nvidia_ids[@]}" >> "$tmp_file"
          fi
          ;;
        wsl)
          printf '%s\n' '    devices:' '      - /dev/dxg:/dev/dxg' >> "${tmp_file}"
          ;;
      esac
      continue
    fi
    if [[ "$line" == '      - NVIDIA_VISIBLE_DEVICES='* ]]; then
      if [[ "$SCRAPEFUN_GPU_MODE" != nvidia ]]; then
        printf '%s\n' '      - NVIDIA_VISIBLE_DEVICES=void' >> "$tmp_file"
      fi
      continue
    fi
    if [[ "$line" == '      # __APP_GPU_ENV__' && "$SCRAPEFUN_GPU_MODE" == wsl ]]; then
      wsl_markers=$((wsl_markers + 1))
      cat >> "$tmp_file" <<EOF
      - LD_LIBRARY_PATH=${SCRAPEFUN_WSL_VULKAN_PREFIX}/lib/x86_64-linux-gnu:/usr/lib/wsl/lib
      - VK_ICD_FILENAMES=${SCRAPEFUN_WSL_VULKAN_PREFIX}/share/vulkan/icd.d/dzn_icd.x86_64.json
      - MESA_D3D12_DEFAULT_ADAPTER_NAME=${SCRAPEFUN_WSL_GPU_ADAPTER}
      - IMAGE_UPSCALE_GPU_FALLBACK_POLICY=strict
EOF
      continue
    fi
    if [[ "$line" == '      # __APP_GPU_VOLUMES__' && "$SCRAPEFUN_GPU_MODE" == wsl ]]; then
      wsl_markers=$((wsl_markers + 1))
      printf '      - /usr/lib/wsl:/usr/lib/wsl:ro\n      - %s:%s:ro\n' "$SCRAPEFUN_WSL_VULKAN_PREFIX" "$SCRAPEFUN_WSL_VULKAN_PREFIX" >> "$tmp_file"
      continue
    fi
    printf '%s\n' "${line}" >> "${tmp_file}"
  done < "${COMPOSE_TARGET}"

  if [[ "${marker_found}" -ne 1 || ( "$SCRAPEFUN_GPU_MODE" == wsl && "$wsl_markers" -ne 2 ) ]]; then
    rm -f "${tmp_file}"
    echo -e "${RED}Error: compose template GPU marker not found.${NC}"
    exit 1
  fi

  replace_file_if_changed "${tmp_file}" "${COMPOSE_TARGET}"
}

resolve_app_host_port() {
  if [[ -n "${APP_HOST_PORT}" ]]; then
    validate_app_host_port
    return
  fi

  if [[ -f "${UPDATER_ENV_FILE}" ]]; then
    local existing_port
    existing_port="$(read_env_value "APP_HOST_PORT" "${UPDATER_ENV_FILE}")"
    if [[ -n "${existing_port}" ]]; then
      APP_HOST_PORT="${existing_port}"
      validate_app_host_port
      return
    fi
  fi

  if [[ -f "${LEGACY_ENV_FILE}" ]]; then
    APP_HOST_PORT="$(read_env_value APP_HOST_PORT "$LEGACY_ENV_FILE")"
    if [[ -n "$APP_HOST_PORT" ]]; then validate_app_host_port; return; fi
  fi

  APP_HOST_PORT="8096"

  if [[ -t 1 && -r /dev/tty ]]; then
    local requested_port
    printf "Deploy to which host port? [8096]: " > /dev/tty
    IFS= read -r requested_port < /dev/tty || true
    requested_port="${requested_port//$'\r'/}"
    requested_port="${requested_port//[[:space:]]/}"
    requested_port="${requested_port:-8096}"

    APP_HOST_PORT="${requested_port}"
  fi
  validate_app_host_port
}

resolve_data_dir() {
  if [[ -n "${SCRAPEFUN_DATA_DIR}" ]]; then
    return
  fi

  if [[ -f "${UPDATER_ENV_FILE}" ]]; then
    local existing_data_dir
    existing_data_dir="$(read_env_value "SCRAPEFUN_DATA_DIR" "${UPDATER_ENV_FILE}")"
    if [[ -n "${existing_data_dir}" ]]; then
      SCRAPEFUN_DATA_DIR="${existing_data_dir}"
      return
    fi
  fi

  if [[ -f "${LEGACY_ENV_FILE}" ]]; then
    local legacy_data_dir
    legacy_data_dir="$(read_env_value "SCRAPEFUN_DATA_DIR" "${LEGACY_ENV_FILE}")"
    if [[ -n "${legacy_data_dir}" ]]; then
      SCRAPEFUN_DATA_DIR="${legacy_data_dir}"
      return
    fi
  fi

  SCRAPEFUN_DATA_DIR="${DEFAULT_DATA_DIR}"
}

normalize_gpu_mode() {
  local raw
  raw="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  case "${raw}" in
    auto)
      echo "auto"
      ;;
    none|off|cpu)
      echo "none"
      ;;
    dri|intel|igpu|intel-amd|intel_amd)
      echo "dri"
      ;;
    amd|rocm|kfd)
      echo "dri"
      ;;
    nvidia|cuda)
      echo "nvidia"
      ;;
    wsl|dxg) echo wsl ;;
    *)
      echo -e "${RED}Error: unsupported GPU mode: ${1}${NC}" >&2
      echo -e "${RED}Supported values: auto, none, dri, amd, nvidia, wsl${NC}" >&2
      exit 1
      ;;
  esac
}

list_dri_render_nodes() {
  local candidate
  for candidate in /dev/dri/renderD*; do
    if [[ -c "${candidate}" ]]; then
      printf '%s\n' "${candidate}"
    fi
  done
}

host_has_nvidia_gpu() {
  if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
    return 0
  fi
  if [[ -d /proc/driver/nvidia/gpus ]] && find /proc/driver/nvidia/gpus -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null | grep -q .; then
    return 0
  fi
  return 1
}

host_has_wsl_gpu() {
  [[ -c /dev/dxg && -r /usr/lib/wsl/lib/libd3d12.so ]]
}

docker_server_is_desktop() {
  [[ "$(docker info --format '{{.OperatingSystem}}' 2>/dev/null)" == 'Docker Desktop' ]]
}

docker_has_nvidia_runtime() {
  docker info --format '{{json .Runtimes}}' | grep -q '"nvidia"'
}

resolve_dri_device() {
  if [[ -z "${SCRAPEFUN_DRI_DEVICE}" ]]; then
    SCRAPEFUN_DRI_DEVICE="$(list_dri_render_nodes | sed -n '1p')"
  fi

  if [[ "${SCRAPEFUN_DRI_DEVICE}" == "all" ]]; then
    if [[ ! -d /dev/dri ]]; then
      echo -e "${RED}Error: SCRAPEFUN_DRI_DEVICE=all was requested, but /dev/dri does not exist.${NC}"
      return 1
    fi
    return
  fi

  if [[ ! "${SCRAPEFUN_DRI_DEVICE}" =~ ^/dev/dri/renderD[0-9]+$ ]]; then
    echo -e "${RED}Error: SCRAPEFUN_DRI_DEVICE must be /dev/dri/renderD<number> or 'all'.${NC}"
    return 1
  fi
  if [[ ! -c "${SCRAPEFUN_DRI_DEVICE}" ]]; then
    echo -e "${RED}Error: DRI render node does not exist or is not a character device: ${SCRAPEFUN_DRI_DEVICE}.${NC}"
    echo -e "${RED}Available nodes: $(find /dev/dri -maxdepth 1 -name 'renderD*' -print 2>/dev/null | tr '\n' ' ')${NC}"
    return 1
  fi
}

validate_nvidia_settings() {
  if [[ ! "${NVIDIA_VISIBLE_DEVICES}" =~ ^[A-Za-z0-9_.-]+(,[A-Za-z0-9_.-]+)*$ ]]; then
    echo -e "${RED}Error: NVIDIA_VISIBLE_DEVICES must be 'all' or a comma-separated list of GPU indices/UUIDs.${NC}"
    return 1
  fi

  local compact_capabilities
  compact_capabilities="$(printf '%s' "${NVIDIA_DRIVER_CAPABILITIES}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
  NVIDIA_DRIVER_CAPABILITIES="${compact_capabilities:-compute,utility,video,graphics}"
}

load_saved_gpu_settings() {
  [[ -f "${UPDATER_ENV_FILE}" ]] || return 0
  SCRAPEFUN_WSL_VULKAN_PREFIX="${SCRAPEFUN_WSL_VULKAN_PREFIX:-$(read_env_value SCRAPEFUN_WSL_VULKAN_PREFIX "$UPDATER_ENV_FILE")}"
  SCRAPEFUN_WSL_GPU_ADAPTER="${SCRAPEFUN_WSL_GPU_ADAPTER:-$(read_env_value SCRAPEFUN_WSL_GPU_ADAPTER "$UPDATER_ENV_FILE")}"

  if [[ -z "${SCRAPEFUN_DRI_DEVICE}" ]]; then
    SCRAPEFUN_DRI_DEVICE="$(read_env_value "SCRAPEFUN_DRI_DEVICE" "${UPDATER_ENV_FILE}")"
  fi
  if [[ -z "${NVIDIA_VISIBLE_DEVICES_WAS_SET}" ]]; then
    NVIDIA_VISIBLE_DEVICES="$(read_env_value "NVIDIA_VISIBLE_DEVICES" "${UPDATER_ENV_FILE}")"
    NVIDIA_VISIBLE_DEVICES="${NVIDIA_VISIBLE_DEVICES:-all}"
  fi
  if [[ -z "${NVIDIA_DRIVER_CAPABILITIES_WAS_SET}" ]]; then
    NVIDIA_DRIVER_CAPABILITIES="$(read_env_value "NVIDIA_DRIVER_CAPABILITIES" "${UPDATER_ENV_FILE}")"
    NVIDIA_DRIVER_CAPABILITIES="${NVIDIA_DRIVER_CAPABILITIES:-compute,utility,video,graphics}"
  fi
}

resolve_gpu_mode() {
  local requested_raw=""
  load_saved_gpu_settings
  SAVED_GPU_MODE=""
  if [[ -f "$UPDATER_ENV_FILE" ]]; then
    SAVED_GPU_MODE="$(read_env_value SCRAPEFUN_GPU_MODE "$UPDATER_ENV_FILE")"
  fi

  if [[ -n "${SCRAPEFUN_GPU_MODE}" ]]; then
    requested_raw="${SCRAPEFUN_GPU_MODE}"
  elif [[ -n "${SCRAPEFUN_GPU_MODE_REQUESTED}" ]]; then
    requested_raw="${SCRAPEFUN_GPU_MODE_REQUESTED}"
  elif [[ -f "${UPDATER_ENV_FILE}" ]]; then
    requested_raw="$(read_env_value "SCRAPEFUN_GPU_MODE_REQUESTED" "${UPDATER_ENV_FILE}")"
    if [[ -z "${requested_raw}" ]]; then
      requested_raw="$(read_env_value "SCRAPEFUN_GPU_MODE" "${UPDATER_ENV_FILE}")"
    fi
  fi

  if [[ -n "${requested_raw}" ]]; then
    SCRAPEFUN_GPU_MODE_REQUESTED="$(normalize_gpu_mode "${requested_raw}")"
    if [[ "$(printf '%s' "${requested_raw}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" =~ ^(amd|rocm|kfd)$ ]]; then
      echo -e "${YELLOW}Warning: GPU mode 'amd' is deprecated; using DRI without /dev/kfd.${NC}"
    fi
    return
  fi

  SCRAPEFUN_GPU_MODE_REQUESTED="auto"

  if [[ -t 1 && -r /dev/tty ]]; then
    local selected
    echo "Choose GPU passthrough mode for hardware video decode/transcode and image processing:" > /dev/tty
    echo "  1) auto   - test available GPU paths (recommended)" > /dev/tty
    echo "  2) none   - no GPU passthrough" > /dev/tty
    echo "  3) dri    - Intel / AMD / most NAS via one DRI render node" > /dev/tty
    echo "  4) nvidia - NVIDIA Container Toolkit; limit devices with NVIDIA_VISIBLE_DEVICES" > /dev/tty
    printf "Select GPU mode [1]: " > /dev/tty
    IFS= read -r selected < /dev/tty || true
    selected="${selected//$'\r'/}"
    selected="${selected//[[:space:]]/}"
    case "${selected:-1}" in
      1) SCRAPEFUN_GPU_MODE_REQUESTED="auto" ;;
      2) SCRAPEFUN_GPU_MODE_REQUESTED="none" ;;
      3) SCRAPEFUN_GPU_MODE_REQUESTED="dri" ;;
      4) SCRAPEFUN_GPU_MODE_REQUESTED="nvidia" ;;
      *)
        echo -e "${RED}Error: invalid GPU mode selection.${NC}"
        exit 1
        ;;
    esac
  fi

}

normalize_repository_list() {
  printf '%s\n' "${IMAGE_REPOSITORIES//,/ }"
}

random_hex() {
  local bytes="$1" value
  if command -v openssl >/dev/null 2>&1; then
    value="$(openssl rand -hex "$bytes")" || return 1
  else
    value="$(od -An -v -N "$bytes" -tx1 /dev/urandom | tr -d '[:space:]')" || return 1
  fi
  [[ "${#value}" -eq "$((bytes * 2))" && "$value" =~ ^[0-9a-f]+$ ]] || return 1
  printf '%s\n' "$value"
}

write_server_env_file() {
  local repository="$1"

  if [[ ! -f "${SERVER_ENV_FILE}" ]]; then
    UPDATER_TOKEN="$(random_hex 24)" || { echo 'Error: could not generate a random updater token.' >&2; exit 1; }
    APP_AUTH_SECRET="$(random_hex 32)" || { echo 'Error: could not generate an authentication secret.' >&2; exit 1; }

    (umask 077; cat > "${SERVER_ENV_FILE}") <<EOF
NODE_ENV=production
DATABASE_URL=file:/app/data/db/dev.db
SCRAPETAB_UPDATER_TOKEN=${UPDATER_TOKEN}
APP_AUTH_SECRET=${APP_AUTH_SECRET}
UPDATE_REPOSITORY=${repository}
UPDATE_DOCKERHUB_REPO=${repository}
UPDATE_DEFAULT_CHANNEL=${CHANNEL}
EOF
    echo -e "${YELLOW}Created ${SERVER_ENV_FILE}${NC}"
  else
    echo -e "${YELLOW}Keeping existing ${SERVER_ENV_FILE}${NC}"
    if [[ -z "$(read_env_value "APP_AUTH_SECRET" "${SERVER_ENV_FILE}")" && -z "$(read_env_value "JWT_SECRET" "${SERVER_ENV_FILE}")" ]]; then
      APP_AUTH_SECRET="$(random_hex 32)" || { echo 'Error: could not generate an authentication secret.' >&2; exit 1; }
      upsert_env_value "APP_AUTH_SECRET" "${APP_AUTH_SECRET}" "${SERVER_ENV_FILE}"
    fi
    upsert_env_value "UPDATE_REPOSITORY" "${repository}" "${SERVER_ENV_FILE}"
    upsert_env_value "UPDATE_DOCKERHUB_REPO" "${repository}" "${SERVER_ENV_FILE}"
    upsert_env_value "UPDATE_DEFAULT_CHANNEL" "${CHANNEL}" "${SERVER_ENV_FILE}"
  fi

  chmod 600 "${SERVER_ENV_FILE}" 2>/dev/null || echo -e "${YELLOW}Warning: could not restrict permissions on ${SERVER_ENV_FILE}.${NC}"
}

write_updater_env_file() {
  local repository="$1"
  local tmp_file
  tmp_file="$(create_deploy_tmp_file ".updater.env.tmp")"

  cat > "${tmp_file}" <<EOF
SCRAPETAB_IMAGE=${repository}:${TAG}
SCRAPETAB_UPDATER_IMAGE=${repository}-updater:${TAG}
UPDATE_CURRENT_TAG=${TAG}
UPDATE_DEFAULT_CHANNEL=${CHANNEL}
UPDATE_REPOSITORY=${repository}
UPDATE_DOCKERHUB_REPO=${repository}
APP_HOST_PORT=${APP_HOST_PORT}
SCRAPEFUN_DATA_DIR=${SCRAPEFUN_DATA_DIR}
SCRAPEFUN_GPU_MODE=${SCRAPEFUN_GPU_MODE}
SCRAPEFUN_GPU_MODE_REQUESTED=${SCRAPEFUN_GPU_MODE_REQUESTED}
SCRAPEFUN_DRI_DEVICE=${SCRAPEFUN_DRI_DEVICE}
NVIDIA_VISIBLE_DEVICES=${NVIDIA_VISIBLE_DEVICES}
NVIDIA_DRIVER_CAPABILITIES=${NVIDIA_DRIVER_CAPABILITIES}
SCRAPEFUN_WSL_VULKAN_PREFIX=${SCRAPEFUN_WSL_VULKAN_PREFIX}
SCRAPEFUN_WSL_GPU_ADAPTER=${SCRAPEFUN_WSL_GPU_ADAPTER}
COMPOSE_PROJECT_NAME=scrapefun
EOF

  # Keep user-provided interpolation variables when updating managed keys.
  if [[ -f "$UPDATER_ENV_FILE" ]]; then
    local merged_file
    merged_file="$(create_deploy_tmp_file '.updater.env.merge')"
    awk '
      NR==FNR { pos=index($0,"="); if(pos) { key=substr($0,1,pos-1); values[key]=$0; order[++n]=key }; next }
      { pos=index($0,"="); key=pos?substr($0,1,pos-1):"";
        if(key in values) { if(!seen[key]++) print values[key] } else print }
      END { for(i=1;i<=n;i++) if(!seen[order[i]]) print values[order[i]] }
    ' "$tmp_file" "$UPDATER_ENV_FILE" > "$merged_file"
    rm -f "$tmp_file"
    tmp_file="$merged_file"
  fi

  if [[ -f "${UPDATER_ENV_FILE}" ]] && cmp -s "${tmp_file}" "${UPDATER_ENV_FILE}"; then
    rm -f "${tmp_file}"
    chmod 600 "${UPDATER_ENV_FILE}" 2>/dev/null || echo -e "${YELLOW}Warning: could not restrict permissions on ${UPDATER_ENV_FILE}.${NC}"
    return
  fi

  if ! mv "${tmp_file}" "${UPDATER_ENV_FILE}" 2>/dev/null; then
    rm -f "${tmp_file}"
    print_permission_help "${UPDATER_ENV_FILE}"
    exit 1
  fi
  chmod 600 "${UPDATER_ENV_FILE}" 2>/dev/null || echo -e "${YELLOW}Warning: could not restrict permissions on ${UPDATER_ENV_FILE}.${NC}"
}

compose_deploy() {
  local files=()
  [[ ! -f "$SERVER_ENV_FILE" ]] || files+=(--env-file "$SERVER_ENV_FILE")
  [[ ! -f "$LEGACY_ENV_FILE" ]] || files+=(--env-file "$LEGACY_ENV_FILE")
  docker compose ${files[@]+"${files[@]}"} --env-file "$UPDATER_ENV_FILE" -f "$COMPOSE_TARGET" "$@"
}

remove_legacy_container_if_needed() {
  local container_name="$1"
  local container_id
  container_id="$(docker ps -aq --filter "name=^/${container_name}$" | head -n 1)"

  if [[ -z "${container_id}" ]]; then
    return
  fi

  local project_label
  project_label="$(docker inspect -f '{{ index .Config.Labels "com.docker.compose.project" }}' "${container_id}" 2>/dev/null || true)"
  if [[ "${project_label}" == "scrapefun" ]]; then
    return
  fi

  echo -e "${YELLOW}Removing legacy container ${container_name} (${container_id}) before starting Compose services.${NC}"
  docker rm -f "${container_id}" >/dev/null
}

ensure_legacy_data_is_safe() {
  local migration_script="${OPERATIONS_DIR}/migrate-docker-data-root.sh"
  local container_id
  container_id="$(docker ps -aq --filter 'name=^/scrapefun$' | head -n 1)"
  [[ -n "${container_id}" ]] || return 0

  if [[ ! -x "${migration_script}" ]]; then
    echo -e "${RED}Error: Docker data migration helper is missing: ${migration_script}${NC}"
    exit 1
  fi

  local check_status=0
  "${migration_script}" --check --container scrapefun --target "${SCRAPEFUN_DATA_DIR}" || check_status=$?
  if [[ "${check_status}" -eq 0 ]]; then
    return 0
  fi
  if [[ "${check_status}" -ne 2 ]]; then
    echo -e "${RED}Error: unable to verify the existing Docker data layout.${NC}"
    exit 1
  fi

  local migration_mode=--upgrade
  [[ "$MIGRATE_LEGACY_DATA" -ne 1 ]] || migration_mode=--migrate
  "${migration_script}" \
    "$migration_mode" \
    --container scrapefun \
    --target "${SCRAPEFUN_DATA_DIR}" \
    --manifest "${DEPLOY_DIR}/data-migration-$(date -u +%Y%m%dT%H%M%SZ).sha256" \
    --leave-stopped
}

try_pull_images() {
  local repository
  local pull_failed=1

  for repository in $(normalize_repository_list); do
    [[ -n "${repository}" ]] || continue
    echo -e "${YELLOW}Trying image source: ${repository}:${TAG}${NC}"
    write_updater_env_file "${repository}"

    if compose_deploy pull; then
      SELECTED_REPOSITORY="${repository}"
      return 0
    fi

    pull_failed=1
    echo -e "${YELLOW}Image source failed: ${repository}:${TAG}${NC}"
  done

  return "${pull_failed}"
}

resolve_bundle_url() {
  if [[ -n "${IMAGE_BUNDLE_URL}" ]]; then
    printf '%s\n' "${IMAGE_BUNDLE_URL}"
    return
  fi

  printf '%s/scrapefun-image-linux-amd64-%s.tar.gz\n' "${IMAGE_BUNDLE_BASE_URL%/}" "${CHANNEL}"
}

load_image_bundle() {
  if [[ "${SCRAPEFUN_SKIP_IMAGE_BUNDLE}" == "1" ]]; then
    return 1
  fi

  local bundle_url
  bundle_url="$(resolve_bundle_url)" || return 1

  local bundle_file
  bundle_file="$(create_deploy_tmp_file ".scrapefun-image.tar.gz")"

  echo -e "${YELLOW}Trying offline image bundle: ${bundle_url}${NC}"
  if ! download_file "${bundle_url}" "${bundle_file}"; then
    rm -f "${bundle_file}"
    return 1
  fi

  if ! gzip -dc "${bundle_file}" | docker load; then
    rm -f "${bundle_file}"
    return 1
  fi
  rm -f "${bundle_file}"

  SELECTED_REPOSITORY="${IMAGE_BUNDLE_REPOSITORY}"
  write_updater_env_file "${SELECTED_REPOSITORY}"
  if ! docker image inspect "${SELECTED_REPOSITORY}:${TAG}" >/dev/null 2>&1 \
    || ! docker image inspect "${SELECTED_REPOSITORY}-updater:${TAG}" >/dev/null 2>&1; then
    echo -e "${YELLOW}Offline bundle does not contain both app and updater images for ${TAG}.${NC}"
    return 1
  fi
  return 0
}

validate_compose_configuration() {
  if ! compose_deploy config --quiet; then
    echo -e "${RED}Error: generated Docker Compose configuration is invalid.${NC}"
    if [[ "${SCRAPEFUN_GPU_MODE}" == "nvidia" ]]; then
      echo -e "${RED}Check Docker Compose GPU reservations and the NVIDIA container runtime.${NC}"
    fi
    exit 1
  fi
}

gpu_preflight_container_script() {
  cat <<'EOF'
set -eu

if [ "$(id -u)" != "1000" ]; then
  echo "entrypoint did not drop privileges to UID 1000" >&2
  exit 10
fi

ffmpeg=${FFMPEG_PATH:-ffmpeg}
probe_dir=$(mktemp -d)
sample="$probe_dir/h264.mp4"
video_decoder=
video_encoder=
comic_status=unavailable

decode_h264() {
  timeout 15 "$ffmpeg" -hide_banner -loglevel error -xerror -y "$@" -i "$sample" \
    -vf hwdownload,format=nv12 -frames:v 2 -an -f framemd5 "$probe_dir/decoded.txt" \
    && grep -q '^0,' "$probe_dir/decoded.txt"
}

encode_h264() {
  timeout 15 "$ffmpeg" -hide_banner -loglevel error -xerror -y "$@" \
    -frames:v 2 -an -f h264 "$probe_dir/encoded.h264" \
    && [ -s "$probe_dir/encoded.h264" ]
}

check_video() {
  timeout 15 "$ffmpeg" -hide_banner -loglevel error -f lavfi -i testsrc2=s=320x192:r=24 \
    -frames:v 4 -c:v libx264 -threads 1 -preset ultrafast "$sample" || return 1

  if [ "${SCRAPEFUN_PREFLIGHT_NVIDIA:-0}" = 1 ]; then
    if decode_h264 -hwaccel cuda -hwaccel_output_format cuda; then video_decoder=NVDEC; fi
    if encode_h264 -f lavfi -i color=s=320x192:r=24 -c:v h264_nvenc -pix_fmt yuv420p; then video_encoder=NVENC; fi
    return 0
  fi

  if [ "$SCRAPEFUN_PREFLIGHT_DRI_DEVICE" = all ]; then
    set -- /dev/dri/renderD*
  else
    set -- "$SCRAPEFUN_PREFLIGHT_DRI_DEVICE"
  fi
  for render_node do
    if ! { [ -c "$render_node" ] && [ -r "$render_node" ] && [ -w "$render_node" ]; }; then
      echo "UID 1000 cannot access $render_node" >&2
      continue
    fi
    if [ -z "$video_decoder" ]; then
      if decode_h264 -hwaccel vaapi -hwaccel_device "$render_node" -hwaccel_output_format vaapi; then
        video_decoder="VAAPI ($render_node)"
      elif decode_h264 -init_hw_device "qsv=sfhw,child_device=$render_node,child_device_type=vaapi" \
        -hwaccel qsv -hwaccel_device sfhw -hwaccel_output_format qsv; then
        video_decoder="QSV ($render_node)"
      fi
    fi
    if [ -z "$video_encoder" ]; then
      if encode_h264 -vaapi_device "$render_node" -f lavfi -i color=s=320x192:r=24 \
        -vf format=nv12,hwupload -c:v h264_vaapi -rc_mode CQP -qp 23; then
        video_encoder="VAAPI ($render_node)"
      elif encode_h264 -init_hw_device "qsv=sfhw,child_device=$render_node,child_device_type=vaapi" \
        -filter_hw_device sfhw -f lavfi -i color=s=320x192:r=24 -vf format=nv12,hwupload=extra_hw_frames=64 \
        -c:v h264_qsv -global_quality 23 -low_power 1; then
        video_encoder="QSV ($render_node)"
      fi
    fi
    [ -z "$video_decoder" ] || [ -z "$video_encoder" ] || break
  done
}

if [ "${SCRAPEFUN_PREFLIGHT_NVIDIA:-0}" = 1 ] || [ -n "${SCRAPEFUN_PREFLIGHT_DRI_DEVICE:-}" ]; then
  check_video || true
fi
printf 'H.264 hardware decode: %s\n' "${video_decoder:-unavailable}"
printf 'H.264 hardware encode: %s\n' "${video_encoder:-unavailable}"

check_comic_gpu() (
  export XDG_RUNTIME_DIR="$probe_dir"
  timeout 20 vulkaninfo --summary > "$probe_dir/vulkan.txt" 2>&1 || { cat "$probe_dir/vulkan.txt" >&2; return 1; }
  if ! grep -Eiq 'deviceType.*(DISCRETE_GPU|INTEGRATED_GPU|VIRTUAL_GPU)' "$probe_dir/vulkan.txt"; then
    echo 'No hardware Vulkan device was found.' >&2
    return 1
  fi
  if [ "${SCRAPEFUN_PREFLIGHT_NVIDIA:-0}" = 1 ] && ! grep -Eiq 'deviceName.*NVIDIA' "$probe_dir/vulkan.txt"; then
    echo 'Vulkan did not enumerate an NVIDIA device.' >&2
    return 1
  fi
  cd /app/server || return 1
  timeout 90 node --input-type=module <<'JS'
import fs from 'node:fs';
import { imageUpscaleService } from '/app/server/dist/services/image-upscale.service.js';
(async () => {
  const report = await imageUpscaleService.getRuntimeReport(false, 0);
  if (report.selectedDevice?.kind !== 'hardware') throw Error('GPU 0 is not a hardware Vulkan device');
  const result = await imageUpscaleService.upscaleWithWaifu2xFast({
    sourceKey: 'w2xex-install-check', input: fs.readFileSync('/app/public/comic-backgrounds/woodBG1-thumb.webp'), inputExt: '.webp',
    engine: 'realesrgan', model: 'realesrgan:universal-fast-w2xex', gpuId: 0, fallbackPolicy: 'strict', tileSize: 64, jobs: '1:1:1'
  });
  if (result.execution.effectiveBackend !== 'gpu' || !fs.statSync(result.path).size) throw Error('W2xEX GPU smoke test produced no output');
  console.log(JSON.stringify({ device: report.selectedDevice, execution: result.execution }));
})().catch(error => { console.error(error); process.exit(22); });
JS
)
if check_comic_gpu; then comic_status=available; fi
printf 'Comic enhancement (Vulkan/NCNN): %s\n' "$comic_status"

score=0
if [ -n "$video_decoder" ]; then score=$((score + 4)); fi
if [ -n "$video_encoder" ]; then score=$((score + 2)); fi
if [ "$comic_status" = available ]; then score=$((score + 1)); fi
printf 'SCRAPEFUN_GPU_PREFLIGHT_SCORE=%s\n' "$score"
[ "$score" -gt 0 ]
EOF
}

run_gpu_preflight() {
  local image_ref="${SELECTED_REPOSITORY}:${TAG}"
  local output_file
  local status=0
  local -a docker_args=(run --rm --init --security-opt no-new-privileges:true)
  GPU_PREFLIGHT_SCORE=0
  output_file="$(create_deploy_tmp_file ".gpu-preflight.log")"

  case "${SCRAPEFUN_GPU_MODE}" in
    dri)
      if [[ "${SCRAPEFUN_DRI_DEVICE}" == "all" ]]; then
        docker_args+=(--device /dev/dri:/dev/dri -e SCRAPEFUN_PREFLIGHT_DRI_DEVICE=all)
      else
        docker_args+=(--device "${SCRAPEFUN_DRI_DEVICE}:${SCRAPEFUN_DRI_DEVICE}" -e "SCRAPEFUN_PREFLIGHT_DRI_DEVICE=${SCRAPEFUN_DRI_DEVICE}")
      fi
      ;;
    nvidia)
      local request=all
      if [[ "$NVIDIA_VISIBLE_DEVICES" != all ]]; then
        request="\"device=${NVIDIA_VISIBLE_DEVICES}\""
      fi
      docker_args+=(
        --gpus "$request"
        -e "NVIDIA_DRIVER_CAPABILITIES=${NVIDIA_DRIVER_CAPABILITIES}"
        -e SCRAPEFUN_PREFLIGHT_NVIDIA=1
      )
      ;;
    wsl)
      docker_args+=(--device /dev/dxg:/dev/dxg
        --mount type=bind,src=/usr/lib/wsl,dst=/usr/lib/wsl,readonly
        --mount "type=bind,src=$SCRAPEFUN_WSL_VULKAN_PREFIX,dst=$SCRAPEFUN_WSL_VULKAN_PREFIX,readonly"
        -e "LD_LIBRARY_PATH=$SCRAPEFUN_WSL_VULKAN_PREFIX/lib/x86_64-linux-gnu:/usr/lib/wsl/lib"
        -e "VK_ICD_FILENAMES=$SCRAPEFUN_WSL_VULKAN_PREFIX/share/vulkan/icd.d/dzn_icd.x86_64.json"
        -e "MESA_D3D12_DEFAULT_ADAPTER_NAME=$SCRAPEFUN_WSL_GPU_ADAPTER")
      ;;
  esac

  echo -e "${YELLOW}Checking container GPU workloads (${SCRAPEFUN_GPU_MODE}${SCRAPEFUN_DRI_DEVICE:+: ${SCRAPEFUN_DRI_DEVICE}})...${NC}"
  docker_args+=("${image_ref}" /bin/sh -c "$(gpu_preflight_container_script)")
  if command -v timeout >/dev/null 2>&1; then
    timeout 240 docker "${docker_args[@]}" > "${output_file}" 2>&1 || status=$?
  else
    docker "${docker_args[@]}" > "${output_file}" 2>&1 || status=$?
  fi

  local result
  result="$(sed -n 's/^SCRAPEFUN_GPU_PREFLIGHT_SCORE=\([0-7]\)$/\1/p' "$output_file" | tail -n 1)"
  if [[ "$status" -eq 0 && "${result:-0}" -gt 0 ]]; then
    GPU_PREFLIGHT_SCORE="$result"
    grep -E '^(H\.264 hardware |Comic enhancement )' "$output_file" || true
    rm -f "${output_file}"
    return 0
  fi

  echo -e "${RED}GPU preflight failed for ${SCRAPEFUN_GPU_MODE} (exit ${status}).${NC}"
  sed -n '1,160p' "${output_file}" >&2
  rm -f "${output_file}"
  return 1
}

prepare_gpu_environment() {
  if [[ "$SCRAPEFUN_GPU_MODE" == wsl ]]; then
    SCRAPEFUN_WSL_VULKAN_PREFIX="${SCRAPEFUN_WSL_VULKAN_PREFIX:-/opt/scrapefun-wsl-vulkan/mesa-26.1.4}"
    SCRAPEFUN_WSL_GPU_ADAPTER="${SCRAPEFUN_WSL_GPU_ADAPTER:-NVIDIA}"
    export SCRAPEFUN_WSL_VULKAN_PREFIX SCRAPEFUN_WSL_GPU_ADAPTER
  fi
  bash "$OPERATIONS_DIR/ensure-comic-gpu-environment.sh" "$SCRAPEFUN_GPU_MODE" docker "$DEPLOY_DIR/wsl-gpu" "$SCRAPEFUN_GPU_MODE_REQUESTED"
}

configure_auto_gpu() {
  local preferred_dri="$SCRAPEFUN_DRI_DEVICE" requested_nvidia="$NVIDIA_VISIBLE_DEVICES"
  local candidate dri_device desktop=0 has_nvidia=0
  local best_mode=none best_score=0 best_dri='' best_nvidia="$requested_nvidia"
  local -a candidates=() checked=() nvidia_devices=()

  if docker_server_is_desktop; then desktop=1; fi
  if host_has_nvidia_gpu || { [[ "$desktop" = 1 ]] && host_has_wsl_gpu; }; then has_nvidia=1; fi
  if [[ "$SAVED_GPU_MODE" == dri && -n "$preferred_dri" ]]; then candidates+=("dri:$preferred_dri"); fi
  if [[ "$has_nvidia" = 1 ]]; then candidates+=("nvidia:$requested_nvidia"); fi
  if [[ -n "$preferred_dri" ]]; then candidates+=("dri:$preferred_dri"); fi
  if [[ -z "$SCRAPEFUN_DRI_DEVICE_WAS_SET" ]]; then
    while IFS= read -r dri_device; do
      candidates+=("dri:$dri_device")
    done < <(list_dri_render_nodes)
  fi
  if [[ "$has_nvidia" = 1 && "$desktop" = 0 ]] && ! docker_has_nvidia_runtime; then
    candidates+=("nvidia-setup:$requested_nvidia")
  fi
  if [[ "$has_nvidia" = 1 && "$requested_nvidia" == all ]] && command -v nvidia-smi >/dev/null 2>&1; then
    while IFS= read -r candidate; do
      if [[ "$candidate" == GPU-* ]]; then nvidia_devices+=("nvidia:$candidate"); fi
    done < <(nvidia-smi --query-gpu=uuid --format=csv,noheader 2>/dev/null || true)
    if [[ -n ${nvidia_devices[1]+x} ]]; then candidates+=("${nvidia_devices[@]}"); fi
  fi
  if [[ "$desktop" = 0 ]] && host_has_wsl_gpu; then candidates+=(wsl:); fi

  for candidate in ${candidates[@]+"${candidates[@]}"}; do
    case " ${checked[*]:-} " in *" $candidate "*) continue ;; esac
    checked+=("$candidate")
    SCRAPEFUN_GPU_MODE="${candidate%%:*}"
    SCRAPEFUN_DRI_DEVICE=''
    case "$SCRAPEFUN_GPU_MODE" in
      dri)
        SCRAPEFUN_DRI_DEVICE="${candidate#*:}"
        resolve_dri_device || continue
        ;;
      nvidia|nvidia-setup)
        NVIDIA_VISIBLE_DEVICES="${candidate#*:}"
        validate_nvidia_settings || continue
        if [[ "$SCRAPEFUN_GPU_MODE" == nvidia-setup ]]; then
          [[ "$best_score" -lt 2 ]] || continue
          SCRAPEFUN_GPU_MODE=nvidia
          if ! prepare_gpu_environment; then
            echo -e "${YELLOW}NVIDIA runtime setup failed; trying the remaining GPU paths.${NC}"
            continue
          fi
        fi
        ;;
      wsl)
        # This path supplies Vulkan only. Prefer a working video path when one is available.
        [[ "$best_score" -eq 0 ]] || continue
        if ! prepare_gpu_environment; then
          echo -e "${YELLOW}WSL2 Vulkan setup failed; continuing without that path.${NC}"
          continue
        fi
        ;;
    esac
    if run_gpu_preflight && [[ "$GPU_PREFLIGHT_SCORE" -gt "$best_score" ]]; then
      best_score="$GPU_PREFLIGHT_SCORE"
      best_mode="$SCRAPEFUN_GPU_MODE"
      best_dri="$SCRAPEFUN_DRI_DEVICE"
      best_nvidia="$NVIDIA_VISIBLE_DEVICES"
      if [[ "$best_score" -eq 7 ]]; then break; fi
    fi
  done

  SCRAPEFUN_GPU_MODE="$best_mode"
  SCRAPEFUN_DRI_DEVICE="$best_dri"
  NVIDIA_VISIBLE_DEVICES="$best_nvidia"
  if [[ "$best_mode" == none ]]; then
    echo -e "${YELLOW}No GPU workload passed validation; continuing in CPU mode.${NC}"
  fi
}

configure_gpu() {
  SCRAPEFUN_GPU_MODE="$SCRAPEFUN_GPU_MODE_REQUESTED"
  case "$SCRAPEFUN_GPU_MODE" in
    none) SCRAPEFUN_DRI_DEVICE=''; return 0 ;;
    auto) configure_auto_gpu; return ;;
    dri) resolve_dri_device || return 1 ;;
    nvidia)
      SCRAPEFUN_DRI_DEVICE=''
      validate_nvidia_settings || return 1
      if run_gpu_preflight; then return 0; fi
      if ! docker_server_is_desktop && ! docker_has_nvidia_runtime; then
        prepare_gpu_environment || return 1
      else
        return 1
      fi
      ;;
    wsl)
      SCRAPEFUN_DRI_DEVICE=''
      if docker_server_is_desktop; then
        echo 'The WSL2 Vulkan path needs a Docker daemon in the same distribution. For Docker Desktop, use auto or nvidia.' >&2
        return 1
      fi
      prepare_gpu_environment || return 1
      ;;
  esac
  run_gpu_preflight
}

resolve_app_host_port
resolve_data_dir
resolve_gpu_mode

# Keep the installed Compose and updater state intact until the new GPU path
# and configuration have passed validation.
INSTALLED_COMPOSE_TARGET="$COMPOSE_TARGET"
INSTALLED_UPDATER_ENV_FILE="$UPDATER_ENV_FILE"
STAGED_COMPOSE_TARGET="$(mktemp "$DEPLOY_DIR/.docker-compose.stage.XXXXXX")"
STAGED_UPDATER_ENV_FILE=''
trap 'rm -f -- "$STAGED_COMPOSE_TARGET" "$STAGED_UPDATER_ENV_FILE"' EXIT
STAGED_UPDATER_ENV_FILE="$(mktemp "$DEPLOY_DIR/.updater.env.stage.XXXXXX")"
COMPOSE_TARGET="$STAGED_COMPOSE_TARGET"
UPDATER_ENV_FILE="$STAGED_UPDATER_ENV_FILE"
if [[ -f "$INSTALLED_UPDATER_ENV_FILE" ]]; then
  cp "$INSTALLED_UPDATER_ENV_FILE" "$UPDATER_ENV_FILE"
fi
download_compose
install_operation_scripts

mkdir -p \
  "${SCRAPEFUN_DATA_DIR}/db" \
  "${SCRAPEFUN_DATA_DIR}/images" \
  "${SCRAPEFUN_DATA_DIR}/user-avatars" \
  "${SCRAPEFUN_DATA_DIR}/config" \
  "${SCRAPEFUN_DATA_DIR}/custom-scrapers" \
  "${SCRAPEFUN_DATA_DIR}/local-subtitles" \
  "${SCRAPEFUN_DATA_DIR}/book-cache" \
  "${SCRAPEFUN_DATA_DIR}/book-tts-cache" \
  "${SCRAPEFUN_DATA_DIR}/comic-cache" \
  "${SCRAPEFUN_DATA_DIR}/image-cache" \
  "${SCRAPEFUN_DATA_DIR}/video-proxy-cache" \
  "${SCRAPEFUN_DATA_DIR}/transcode-cache" \
  "${SCRAPEFUN_DATA_DIR}/image-upscale-cache" \
  "${SCRAPEFUN_DATA_DIR}/models" \
  "${SCRAPEFUN_DATA_DIR}/logs" \
  "${SCRAPEFUN_DATA_DIR}/cache" \
  "${SCRAPEFUN_DATA_DIR}/temp"

TAG="latest"
if [[ "${CHANNEL}" == "beta" ]]; then
  TAG="beta"
fi

SELECTED_REPOSITORY="${REPOSITORY}"
write_server_env_file "${SELECTED_REPOSITORY}"
write_updater_env_file "${SELECTED_REPOSITORY}"
validate_compose_configuration

echo -e "${GREEN}========================================${NC}"
if [[ "${ACTION}" == "update" ]]; then
  echo -e "${GREEN}ScrapeFun Compose Update${NC}"
else
  echo -e "${GREEN}ScrapeFun Compose Deploy${NC}"
fi
echo -e "${GREEN}========================================${NC}"
echo -e "Action: ${YELLOW}${ACTION}${NC}"
echo -e "Channel: ${YELLOW}${CHANNEL}${NC}"
echo -e "Image sources: ${YELLOW}${IMAGE_REPOSITORIES}${NC}"
echo -e "Host port: ${YELLOW}${APP_HOST_PORT}${NC}"
echo -e "Data dir: ${YELLOW}${SCRAPEFUN_DATA_DIR}${NC}"
echo -e "GPU request: ${YELLOW}${SCRAPEFUN_GPU_MODE_REQUESTED}${NC}"
echo -e "Deploy dir: ${YELLOW}${DEPLOY_DIR}${NC}"
echo ""

cd "${DEPLOY_DIR}"

if ! try_pull_images; then
  echo -e "${YELLOW}All image sources failed. Falling back to downloadable image bundle...${NC}"
  load_image_bundle || {
    echo -e "${RED}Error: failed to pull Docker image and failed to load offline bundle.${NC}"
    exit 1
  }
fi

if ! configure_gpu; then
  echo -e "${RED}Error: explicit GPU configuration failed validation; deployment was not started.${NC}" >&2
  exit 1
fi
echo -e "GPU effective mode: ${YELLOW}${SCRAPEFUN_GPU_MODE}${NC}"
if [[ "$SCRAPEFUN_GPU_MODE" == dri ]]; then
  echo -e "DRI device: ${YELLOW}${SCRAPEFUN_DRI_DEVICE}${NC}"
elif [[ "$SCRAPEFUN_GPU_MODE" == nvidia ]]; then
  echo -e "NVIDIA devices: ${YELLOW}${NVIDIA_VISIBLE_DEVICES}${NC}"
fi
render_compose_with_gpu_mode
write_server_env_file "${SELECTED_REPOSITORY}"
write_updater_env_file "${SELECTED_REPOSITORY}"
validate_compose_configuration

ensure_legacy_data_is_safe
replace_file_if_changed "$COMPOSE_TARGET" "$INSTALLED_COMPOSE_TARGET"
replace_file_if_changed "$UPDATER_ENV_FILE" "$INSTALLED_UPDATER_ENV_FILE"
COMPOSE_TARGET="$INSTALLED_COMPOSE_TARGET"
UPDATER_ENV_FILE="$INSTALLED_UPDATER_ENV_FILE"
# The freshly rendered template now carries the complete deployment contract.
rm -f "$DEPLOY_DIR/.updater-compose-compat.json"
remove_legacy_container_if_needed "scrapefun"
remove_legacy_container_if_needed "scrapefun-updater"
if [[ "${ACTION}" == "update" ]]; then
  echo -e "${YELLOW}Recreating changed Compose services without stopping the project...${NC}"
  compose_deploy up -d --remove-orphans
else
  compose_deploy up -d
fi

bash "${DEPLOY_DIR}/scrapefun" wait-ready

echo ""
if [[ "${ACTION}" == "update" ]]; then
  echo -e "${GREEN}Update complete.${NC}"
else
  echo -e "${GREEN}Deployment complete.${NC}"
fi
echo -e "Image: ${YELLOW}${SELECTED_REPOSITORY}:${TAG}${NC}"
echo -e "Open: ${YELLOW}http://<your-server-ip>:${APP_HOST_PORT}${NC}"
echo -e "Compose file: ${YELLOW}${COMPOSE_TARGET}${NC}"
echo -e "Server env: ${YELLOW}${SERVER_ENV_FILE}${NC}"
echo -e "Updater env: ${YELLOW}${UPDATER_ENV_FILE}${NC}"
echo -e "Operations: ${YELLOW}${OPERATIONS_DIR}${NC}"
echo -e "Manage: ${YELLOW}${DEPLOY_DIR}/scrapefun${NC}"
echo -e "Status: ${YELLOW}${DEPLOY_DIR}/scrapefun status${NC}"
bash "${DEPLOY_DIR}/scrapefun" url
echo ""
echo -e "Later update by running the same one-click command again:"
echo -e "  ${YELLOW}curl -fsSL https://raw.githubusercontent.com/${GITHUB_REPO}/${GITHUB_BRANCH}/scripts/one-click-compose-deploy.sh | bash -s -- ${CHANNEL} ${DEPLOY_DIR}${NC}"
echo -e "Or use the app Settings page to switch Stable/Beta and click Update."
}
main "$@"
