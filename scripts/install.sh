#!/usr/bin/env bash
# G4 (docs/39) — installer biner Tiko-Agent ala `curl | bash`:
# unduh binary release terbaru, verifikasi SHA256, lalu pasang ke ~/.local/bin.
#
# Pemakaian:
#   curl -fsSL https://raw.githubusercontent.com/kiosmarmer-commits/Tiko-Agent/main/scripts/install.sh | bash
#   bash install.sh [--prefix DIR] [--version TAG] [--verify-provenance]
set -euo pipefail

REPO="kiosmarmer-commits/Tiko-Agent"
PREFIX="${HOME}/.local"
VERSION="latest"
VERIFY_PROVENANCE=0

fail() {
  printf 'GAGAL: %s\n' "$*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix)
      [[ $# -ge 2 ]] || fail "--prefix butuh nilai"
      PREFIX="$2"
      shift 2
      ;;
    --version)
      [[ $# -ge 2 ]] || fail "--version butuh nilai"
      VERSION="$2"
      shift 2
      ;;
    --verify-provenance)
      VERIFY_PROVENANCE=1
      shift
      ;;
    *) fail "opsi tak dikenal: $1" ;;
  esac
done

os="$(uname -s)"
arch="$(uname -m)"
case "${os}" in
  Linux) platform_os="linux" ;;
  Darwin) platform_os="darwin" ;;
  MINGW64_NT*|MSYS_NT*|CYGWIN_NT*) platform_os="windows" ;;
  *) fail "OS tidak didukung: ${os}" ;;
esac
case "${arch}" in
  x86_64|amd64) platform_arch="x64" ;;
  aarch64|arm64) platform_arch="arm64" ;;
  *) fail "Arsitektur tidak didukung: ${arch}" ;;
esac

case "${platform_os}-${platform_arch}" in
  linux-x64)
    tiko_artifact="tiko-linux-x64"
    agentd_artifact="agentd-linux-x64"
    bin_ext=""
    ;;
  darwin-arm64)
    tiko_artifact="tiko-darwin-arm64"
    agentd_artifact="agentd-darwin-arm64"
    bin_ext=""
    ;;
  windows-x64)
    tiko_artifact="tiko-windows-x64.exe"
    agentd_artifact="agentd-windows-x64.exe"
    bin_ext=".exe"
    ;;
  *)
    fail "Platform ${platform_os}-${platform_arch} belum memiliki artifact release yang didukung"
    ;;
esac

base_url="https://github.com/${REPO}/releases"
if [[ "${VERSION}" == "latest" ]]; then
  download_url="${base_url}/latest/download"
else
  [[ "${VERSION}" =~ ^[0-9A-Za-z][0-9A-Za-z._-]*$ ]] ||
    fail "format --version tidak valid: ${VERSION}"
  download_url="${base_url}/download/${VERSION}"
fi

bin_dir="${PREFIX}/bin"
tmp_dir="$(mktemp -d)"
stage_dir=""
backup_dir=""
installed=()

run_with_timeout() {
  local secs="$1"
  shift
  if command -v timeout >/dev/null 2>&1; then
    timeout "$secs" "$@"
    return
  fi
  "$@" &
  local pid=$!
  ( sleep "$secs" && kill "$pid" 2>/dev/null ) &
  local watcher=$!
  local rc=0
  if wait "$pid"; then
    rc=0
  else
    rc=$?
  fi
  kill "$watcher" 2>/dev/null || true
  if command -v pkill >/dev/null 2>&1; then
    pkill -P "$watcher" 2>/dev/null || true
  fi
  wait "$watcher" 2>/dev/null || true
  return "$rc"
}

restore_previous() {
  local name
  for name in "${installed[@]}"; do
    if [[ -f "${backup_dir}/${name}" || -L "${backup_dir}/${name}" ]]; then
      mv -f "${backup_dir}/${name}" "${bin_dir}/${name}" || true
    else
      rm -f "${bin_dir}/${name}" || true
    fi
  done
}

cleanup() {
  local rc=$?
  trap - EXIT
  if [[ $rc -ne 0 && ${#installed[@]} -gt 0 ]]; then
    set +e
    restore_previous
    set -e
  fi
  [[ -z "${stage_dir}" ]] || rm -rf "$stage_dir"
  [[ -z "${backup_dir}" ]] || rm -rf "$backup_dir"
  rm -rf "$tmp_dir"
  exit "$rc"
}
trap cleanup EXIT

download() {
  local name="$1"
  if ! curl -fsSL --connect-timeout 15 --max-time 300 --retry 2 --retry-delay 2 \
    --output "${tmp_dir}/${name}" "${download_url}/${name}"; then
    fail "unduhan ${name} gagal"
  fi
}

echo "Mengunduh Tiko-Agent (${platform_os}-${platform_arch}) ..."
artifacts=("$tiko_artifact" "$agentd_artifact" "SHA256SUMS")
if [[ "$VERIFY_PROVENANCE" == 1 ]]; then
  artifacts+=(
    "${tiko_artifact}.attestation.jsonl"
    "${agentd_artifact}.attestation.jsonl"
  )
fi
for name in "${artifacts[@]}"; do
  download "$name"
done

[[ -s "${tmp_dir}/SHA256SUMS" ]] || fail "SHA256SUMS tidak terunduh atau kosong"

if command -v sha256sum >/dev/null 2>&1; then
  sha_cmd=(sha256sum -c)
elif command -v shasum >/dev/null 2>&1; then
  sha_cmd=(shasum -a 256 -c)
else
  fail "tidak ada sha256sum/shasum; instalasi dibatalkan"
fi

verify_file="${tmp_dir}/SHA256SUMS.verify"
: > "$verify_file"
for name in "$tiko_artifact" "$agentd_artifact"; do
  entry="$(awk -v name="$name" '
    {
      file = $2
      sub(/^\*/, "", file)
      if (file == name && length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/) print $0
    }
  ' "${tmp_dir}/SHA256SUMS")"
  count="$(printf '%s\n' "$entry" | awk 'NF { n++ } END { print n + 0 }')"
  [[ "$count" == "1" ]] ||
    fail "SHA256SUMS harus memuat satu entri exact untuk ${name}"
  printf '%s\n' "$entry" >> "$verify_file"
  [[ -s "${tmp_dir}/${name}" ]] || fail "binary ${name} tidak tersedia"
done

if ! (cd "${tmp_dir}" && "${sha_cmd[@]}" SHA256SUMS.verify >/dev/null); then
  fail "Verifikasi SHA256 gagal; unduhan dibatalkan"
fi
echo "SHA256 terverifikasi untuk tiko dan agentd."

if [[ "$VERIFY_PROVENANCE" == 1 ]]; then
  command -v gh >/dev/null 2>&1 ||
    fail "--verify-provenance memerlukan GitHub CLI (gh)"
  for name in "$tiko_artifact" "$agentd_artifact"; do
    if ! gh attestation verify "${tmp_dir}/${name}" \
      --repo "$REPO" \
      --bundle "${tmp_dir}/${name}.attestation.jsonl" \
      --signer-repo "$REPO" \
      --signer-workflow "${REPO}/.github/workflows/release.yml"; then
      fail "verifikasi provenance gagal untuk ${name}"
    fi
  done
  echo "Provenance SLSA terverifikasi untuk tiko dan agentd."
fi

mkdir -p "$bin_dir"
stage_dir="$(mktemp -d "${bin_dir}/.install.XXXXXX")"
backup_dir="$(mktemp -d "${bin_dir}/.backup.XXXXXX")"
bin_tiko="tiko${bin_ext}"
bin_agentd="agentd${bin_ext}"

cp "${tmp_dir}/${tiko_artifact}" "${stage_dir}/${bin_tiko}"
cp "${tmp_dir}/${agentd_artifact}" "${stage_dir}/${bin_agentd}"
chmod +x "${stage_dir}/${bin_tiko}" "${stage_dir}/${bin_agentd}"

if ! run_with_timeout 30 "${stage_dir}/${bin_tiko}" version >/dev/null 2>&1; then
  fail "smoke test tiko version gagal"
fi
if ! run_with_timeout 30 "${stage_dir}/${bin_agentd}" --help >/dev/null 2>&1; then
  fail "smoke test agentd --help gagal"
fi

for name in "$bin_tiko" "$bin_agentd"; do
  if [[ -e "${bin_dir}/${name}" || -L "${bin_dir}/${name}" ]]; then
    cp -a "${bin_dir}/${name}" "${backup_dir}/${name}"
  fi
  installed+=("$name")
  mv -f "${stage_dir}/${name}" "${bin_dir}/${name}"
done

if ! run_with_timeout 30 "${bin_dir}/${bin_tiko}" version >/dev/null 2>&1; then
  fail "smoke test binary terpasang gagal"
fi

echo "Terpasang di ${bin_dir}/${bin_tiko} dan ${bin_dir}/${bin_agentd}."
case ":${PATH}:" in
  *":${bin_dir}:"*) ;;
  *) echo "Catatan: tambahkan ${bin_dir} ke PATH Anda." ;;
esac

# Web UI opsional (fail-soft): unduh bundle release tiko-web-ui.zip bila
# tersedia dan terverifikasi SHA256SUMS. Kegagalan unduh/verifikasi/ekstraksi
# tidak pernah membatalkan instalasi biner.
web_zip="tiko-web-ui.zip"
web_dir="${PREFIX}/share/tiko-web"
if curl -fsSL --connect-timeout 15 --max-time 300 --retry 1 \
  --output "${tmp_dir}/${web_zip}" "${download_url}/${web_zip}"; then
  web_entry="$(awk -v name="${web_zip}" '
    {
      file = $2
      sub(/^\*/, "", file)
      if (file == name && length($1) == 64 && $1 ~ /^[0-9a-fA-F]+$/) print $0
    }
  ' "${tmp_dir}/SHA256SUMS")"
  if [[ -z "${web_entry}" ]]; then
    echo "Catatan: ${web_zip} tanpa entri SHA256SUMS; Web UI dilewati." >&2
  elif ! (cd "${tmp_dir}" && printf '%s\n' "${web_entry}" > web.verify && "${sha_cmd[@]}" web.verify >/dev/null); then
    echo "Catatan: verifikasi SHA256 ${web_zip} gagal; Web UI dilewati." >&2
  elif ! command -v python3 >/dev/null 2>&1; then
    echo "Catatan: python3 tidak tersedia untuk ekstraksi Web UI; lewati." >&2
  elif mkdir -p "${web_dir}" && (cd "${web_dir}" && python3 -m zipfile -e "${tmp_dir}/${web_zip}" .); then
    echo "Web UI terpasang di ${web_dir}."
    echo "Aktifkan: export WEB_ROOT=\"${web_dir}/apps/agent_flutter/build/web\" && tiko daemon restart"
  else
    echo "Catatan: ekstraksi ${web_zip} gagal; biner tetap terpasang." >&2
  fi
else
  echo "Catatan: ${web_zip} tidak tersedia di release ini; Web UI dilewati." >&2
fi
