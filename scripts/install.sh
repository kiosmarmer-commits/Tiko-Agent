#!/usr/bin/env bash
# G4 (docs/39) — installer biner Tiko-Agent ala `curl | bash`:
# unduh binary release terbaru (nama predictible ala OpenCode), verifikasi
# SHA256, lalu pasang ke ~/.local/bin.
#
# Pemakaian:
#   curl -fsSL https://raw.githubusercontent.com/kiosmarmer-commits/Tiko-Agent/main/scripts/install.sh | bash
#   bash install.sh [--prefix DIR] [--version TAG]
set -euo pipefail

REPO="kiosmarmer-commits/Tiko-Agent"
PREFIX="${HOME}/.local"
VERSION="latest"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix) PREFIX="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    *) echo "opsi tak dikenal: $1" >&2; exit 2 ;;
  esac
done

# Deteksi platform → sufiks nama artifact release (harus cocok dengan
# pola build di .github/workflows/release.yml: tiko-<os>-<arch>).
os="$(uname -s)"
arch="$(uname -m)"
case "${os}" in
  Linux) platform_os="linux" ;;
  Darwin) platform_os="darwin" ;;
  *) echo "OS tidak didukung: ${os}" >&2; exit 1 ;;
esac
case "${arch}" in
  x86_64|amd64) platform_arch="x64" ;;
  aarch64|arm64) platform_arch="arm64" ;;
  *) echo "Arsitektur tidak didukung: ${arch}" >&2; exit 1 ;;
esac

base_url="https://github.com/${REPO}/releases"
if [[ "${VERSION}" == "latest" ]]; then
  download_url="${base_url}/latest/download"
else
  download_url="${base_url}/download/${VERSION}"
fi

bin_dir="${PREFIX}/bin"
mkdir -p "${bin_dir}"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

echo "Mengunduh Tiko-Agent (${platform_os}-${platform_arch}) ..."
for name in "tiko-${platform_os}-${platform_arch}" "agentd-${platform_os}-${platform_arch}" "SHA256SUMS"; do
  curl -fsSL "${download_url}/${name}" -o "${tmp_dir}/${name}"
done

# Verifikasi checksum bila ada entri untuk platform ini (opsional namun
# disarankan; entri SHA256SUMS mencakup semua platform).
if grep -q "tiko-${platform_os}-${platform_arch}" "${tmp_dir}/SHA256SUMS" 2>/dev/null; then
  (cd "${tmp_dir}" && grep -E "tiko-${platform_os}-${platform_arch}|agentd-${platform_os}-${platform_arch}" SHA256SUMS | sha256sum -c - >/dev/null) \
    || { echo "Verifikasi SHA256 gagal; unduhan dibatalkan." >&2; exit 1; }
  echo "SHA256 terverifikasi."
else
  echo "Peringatan: SHA256SUMS tidak berisi entri platform ini; lewati verifikasi." >&2
fi

install -m 0755 "${tmp_dir}/tiko-${platform_os}-${platform_arch}" "${bin_dir}/tiko"
install -m 0755 "${tmp_dir}/agentd-${platform_os}-${platform_arch}" "${bin_dir}/agentd" 2>/dev/null \
  || echo "Peringatan: binary agentd tidak tersedia untuk platform ini."

echo "Terpasang di ${bin_dir}/tiko (dan agentd bila tersedia)."
case ":${PATH}:" in
  *":${bin_dir}:"*) ;;
  *) echo "Catatan: tambahkan ${bin_dir} ke PATH Anda." ;;
esac
"${bin_dir}/tiko" version || true
