#!/usr/bin/env bash
# =============================================================================
# Tiko-Agent — installer sekali-perintah (E5, terinspirasi installer Hermes).
#
# Pemakaian:
#   bash install.sh                       # install + panduan interaktif
#   bash install.sh --yes                 # otomatis: pasang paket pendukung, tanpa tanya
#   bash install.sh --non-interactive     # tanpa tanya, tanpa pasang paket (CI)
#   bash install.sh --prefix /opt/tiko    # lokasi biner kustom
#   bash install.sh --skip-dart-install   # pakai dart yang sudah ada
#   bash install.sh --no-path             # jangan ubah shell rc / buat tautan
#
# Yang dilakukan:
#   1. Cek alat pendukung (curl, unzip) dan ruang disk.
#   2. (Opsional) Pasang Dart SDK stabil (pin 3.13.4, sama dengan CI) ke
#      ~/.tiko/dart-sdk bila `dart` tidak ada / versinya < 3.8.
#   3. `dart pub get`, lalu compile biner release: tiko, agentd.
#   4. Smoke test staging dan daemon loopback, lalu pasang atomik ke prefix.
#   5. Buat `tiko` langsung dikenali: tautan di folder yang sudah ada di PATH,
#      atau daftarkan prefix ke shell rc.
#   6. Uji sandbox (bubblewrap/docker) benar-benar jalan, bukan sekadar ada.
#   7. Di terminal interaktif: panduan setup provider, doctor, dan chat.
#
# Yang TIDAK dilakukan (jujur):
#   - Tidak memasang Flutter SDK / membangun client Flutter (lihat INSTALL.md).
#   - Tidak menyimpan API key dan tidak mengaktifkan allow_host_exec.
# Log: ~/.tiko/install.log
# =============================================================================
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")" && pwd)"
DART_VERSION="3.13.4"
DART_MIN_MAJOR=3
DART_MIN_MINOR=8
SYSTEM_PREFIX="${PREFIX:-}"
PREFIX="${HOME}/.local/bin"
SKIP_DART_INSTALL=0
NO_PATH=0
ASSUME_YES=0
NON_INTERACTIVE=0
ORIG_PATH="$PATH"
# Termux memakai variabel PREFIX sendiri; simpan sebelum ditimpa.
TERMUX_PREFIX=""
[[ "$SYSTEM_PREFIX" == *com.termux* ]] && TERMUX_PREFIX="$SYSTEM_PREFIX"

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m  ✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m  ✗ %s\033[0m\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --prefix) [[ $# -ge 2 ]] || die "--prefix butuh nilai"; PREFIX="$2"; shift 2 ;;
    --yes|-y) ASSUME_YES=1; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --skip-dart-install) SKIP_DART_INSTALL=1; shift ;;
    --no-path) NO_PATH=1; shift ;;
    --help|-h)
      sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *) die "argumen tidak dikenal: $1 (lihat --help)" ;;
  esac
done

# ---------------------------------------------------------------------------
# 0. Interaksi, log, dan alat pendukung.
# ---------------------------------------------------------------------------
interactive() { [[ "$NON_INTERACTIVE" == 0 && "$ASSUME_YES" == 0 && -t 0 && -t 1 ]]; }

confirm() { # confirm "pertanyaan" -> 0 bila setuju
  [[ "$ASSUME_YES" == 1 ]] && return 0
  interactive || return 1
  local ans=""
  read -r -p "  ? $1 [Y/n] " ans || return 1
  [[ -z "$ans" || "$ans" =~ ^[Yy] ]]
}

pkg_install() { # pkg_install <paket...>
  local sudo=()
  if [[ -n "$TERMUX_PREFIX" ]]; then
    pkg install -y "$@"
    return
  fi
  if [[ "$(id -u)" != 0 ]]; then
    command -v sudo >/dev/null 2>&1 || return 1
    sudo=(sudo)
  fi
  if command -v apt-get >/dev/null 2>&1; then
    ${sudo[@]+"${sudo[@]}"} apt-get update -qq &&
      ${sudo[@]+"${sudo[@]}"} apt-get install -y "$@"
  elif command -v dnf >/dev/null 2>&1; then
    ${sudo[@]+"${sudo[@]}"} dnf install -y "$@"
  elif command -v pacman >/dev/null 2>&1; then
    ${sudo[@]+"${sudo[@]}"} pacman -S --noconfirm "$@"
  elif command -v apk >/dev/null 2>&1; then
    ${sudo[@]+"${sudo[@]}"} apk add "$@"
  else
    return 1
  fi
}

LOG_FILE="${HOME}/.tiko/install.log"
STEP="persiapan"
mkdir -p "${HOME}/.tiko"
: > "$LOG_FILE"
STAGE_DIR=""
BACKUP_DIR=""
INSTALLED=()

restore_previous() {
  local name
  for name in "${INSTALLED[@]}"; do
    if [[ -f "${BACKUP_DIR}/${name}" || -L "${BACKUP_DIR}/${name}" ]]; then
      mv -f "${BACKUP_DIR}/${name}" "${PREFIX}/${name}" || true
    else
      rm -f "${PREFIX}/${name}" || true
    fi
  done
}

cleanup() {
  local rc=$?
  trap - EXIT
  set +e
  if [[ $rc -ne 0 && ${#INSTALLED[@]} -gt 0 ]]; then
    restore_previous
  fi
  [[ -z "$STAGE_DIR" ]] || rm -rf "$STAGE_DIR"
  [[ -z "$BACKUP_DIR" ]] || rm -rf "$BACKUP_DIR"
  if [[ $rc -ne 0 ]]; then
    printf "\n  Instalasi gagal pada tahap: %s\n  Log: %s\n  Aman dijalankan ulang: bash install.sh\n" "$STEP" "$LOG_FILE" >&2
  fi
  exit "$rc"
}
trap cleanup EXIT

run_logged() { # jalankan, tampilkan 20 baris terakhir bila gagal
  if ! "$@" >>"$LOG_FILE" 2>&1; then
    tail -n 20 "$LOG_FILE" >&2
    return 1
  fi
}

check_tools() {
  local missing=() t
  for t in curl unzip; do
    command -v "$t" >/dev/null 2>&1 || missing+=("$t")
  done
  if [[ ${#missing[@]} -gt 0 ]] && confirm "Pasang alat yang belum ada: ${missing[*]}?"; then
    pkg_install "${missing[@]}" || warn "gagal memasang ${missing[*]}; memakai fallback python3"
  fi
  local free_kb
  free_kb="$(df -Pk "$HOME" 2>/dev/null | awk 'NR==2 {print $4}')"
  if [[ "$free_kb" =~ ^[0-9]+$ && "$free_kb" -lt 2000000 ]]; then
    warn "ruang kosong kurang dari 2 GB; unduhan atau compile bisa gagal"
  fi
}

# ---------------------------------------------------------------------------
# 1. Pastikan Dart SDK memadai.
# ---------------------------------------------------------------------------
dart_ok() {
  command -v dart >/dev/null 2>&1 || return 1
  local v
  v="$(dart --version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)" || return 1
  local major minor
  major="${v%%.*}"
  minor="$(echo "$v" | cut -d. -f2)"
  [[ "$major" -gt "$DART_MIN_MAJOR" ]] ||
    { [[ "$major" -eq "$DART_MIN_MAJOR" ]] && [[ "$minor" -ge "$DART_MIN_MINOR" ]]; }
}

install_dart() {
  local os arch url zip expected actual published pin_file platform_key
  case "$(uname -s)" in
    Linux) os="linux" ;;
    Darwin) os="macos" ;;
    *) die "OS tidak didukung installer ini: $(uname -s) (lihat INSTALL.md)" ;;
  esac
  case "$(uname -m)" in
    x86_64|amd64) arch="x64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) die "arsitektur tidak didukung: $(uname -m)" ;;
  esac
  platform_key="${os}-${arch}"
  pin_file="${REPO_ROOT}/config/dart-sdk-sha256"
  expected="$(awk -v key="$platform_key" '$1 == key { print $2 }' "$pin_file")"
  [[ "$expected" =~ ^[0-9a-f]{64}$ ]] ||
    die "pin SHA256 untuk ${platform_key} tidak valid di ${pin_file}"
  url="https://storage.googleapis.com/dart-archive/channels/stable/release/${DART_VERSION}/sdk/dartsdk-${os}-${arch}-release.zip"
  local dest="${HOME}/.tiko"
  mkdir -p "$dest"
  zip="${dest}/dartsdk.zip"

  say "Mengunduh Dart SDK ${DART_VERSION} (${os}/${arch})..."
  # Checksum SHA-256 resmi dart-archive diunduh dan diverifikasi — kunci
  # kontras dengan verify_deps.py yang menegakkan sha256 untuk deps pub.
  if command -v curl >/dev/null 2>&1; then
    curl --fail --location --silent --show-error \
      --connect-timeout 15 --max-time 300 --retry 2 --retry-delay 2 \
      --output "$zip" "$url" ||
      die "unduhan gagal (curl)"
    curl --fail --location --silent --show-error \
      --connect-timeout 15 --max-time 300 --retry 2 --retry-delay 2 \
      --output "${zip}.sha256sum" "${url}.sha256sum" ||
      die "unduhan checksum gagal — SDK tidak diverifikasi, instalasi dibatalkan"
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$url" "$zip" <<'PYEOF'
import sys, urllib.request
url, out = sys.argv[1], sys.argv[2]
# Timeout eksplisit — installer tidak boleh menggantung selamanya.
with urllib.request.urlopen(url, timeout=60) as r, open(out, 'wb') as f:
    while True:
        chunk = r.read(1 << 16)
        if not chunk:
            break
        f.write(chunk)
PYEOF
    python3 - "${url}.sha256sum" "${zip}.sha256sum" <<'PYEOF'
import sys, urllib.request
url, out = sys.argv[1], sys.argv[2]
with urllib.request.urlopen(url, timeout=60) as r, open(out, 'wb') as f:
    f.write(r.read())
PYEOF
  else
    die "butuh curl atau python3 untuk mengunduh Dart SDK"
  fi

  say "Verifikasi checksum SHA-256 terhadap pin..."
  published="$(awk 'NR == 1 { print $1 }' "${zip}.sha256sum")"
  [[ "$published" == "$expected" ]] ||
    die "checksum resmi tidak cocok dengan pin ${platform_key}"
  if command -v sha256sum >/dev/null 2>&1; then
    actual="$(sha256sum "$zip" | awk '{print $1}')"
  elif command -v shasum >/dev/null 2>&1; then
    actual="$(shasum -a 256 "$zip" | awk '{print $1}')"
  else
    actual="$(python3 -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$zip")"
  fi
  [ "$actual" = "$expected" ] ||
    die "checksum SHA-256 tidak cocok: $actual != $expected"
  rm -f "${zip}.sha256sum"

  say "Ekstrak ke ${dest}..."
  if command -v unzip >/dev/null 2>&1; then
    unzip -q -o "$zip" -d "$dest"
  else
    python3 - "$zip" "$dest" <<'PYEOF'
import sys, zipfile, os
zip_path, dest = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(zip_path) as z:
    z.extractall(dest)
PYEOF
  fi
  rm -f "$zip"

  export PATH="${dest}/dart-sdk/bin:${PATH}"
  if [[ "$NO_PATH" == 0 ]]; then
    local rc
    for rc in "${HOME}/.bashrc" "${HOME}/.zshrc"; do
      if [[ -f "$rc" ]] && ! grep -q '\.tiko/dart-sdk/bin' "$rc"; then
        printf '\n# Tiko-Agent (Dart SDK)\nexport PATH="%s/.tiko/dart-sdk/bin:$PATH"\n' "$HOME" >> "$rc"
        warn "PATH Dart ditambahkan ke ${rc} — buka terminal baru agar aktif"
      fi
    done
  fi
  dart_ok || die "Dart SDK terpasang tetapi tidak memadai"
  ok "Dart $(dart --version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1) terpasang di ${dest}/dart-sdk"
}

# Dart dari instalasi sebelumnya belum tentu ada di PATH terminal ini.
[[ -x "${HOME}/.tiko/dart-sdk/bin/dart" ]] && export PATH="${HOME}/.tiko/dart-sdk/bin:${PATH}"

STEP="cek alat"
check_tools
command -v python3 >/dev/null 2>&1 ||
  die "python3 diperlukan untuk verifikasi dependensi"

has_sqlite() {
  [[ "$(uname -s)" != Linux || -n "$TERMUX_PREFIX" ]] && return 0
  local f
  for f in /lib/libsqlite3.so.0 /usr/lib/libsqlite3.so.0 /usr/lib64/libsqlite3.so.0 \
    /lib/*-linux-gnu/libsqlite3.so.0 /usr/lib/*-linux-gnu/libsqlite3.so.0; do
    [[ -e "$f" ]] && return 0
  done
  return 1
}

# Tanpa libsqlite3, memori agent jatuh ke penyimpanan cadangan.
if ! has_sqlite && confirm "Pasang libsqlite3 (database memori agent)?"; then
  if command -v apt-get >/dev/null 2>&1; then sqlite_pkg=libsqlite3-0
  elif command -v pacman >/dev/null 2>&1; then sqlite_pkg=sqlite
  else sqlite_pkg=sqlite-libs; fi
  pkg_install "$sqlite_pkg" >>"$LOG_FILE" 2>&1 || warn "gagal memasang $sqlite_pkg (lihat $LOG_FILE)"
fi
has_sqlite || warn "libsqlite3 tidak ada: memori memakai penyimpanan cadangan (JSON)"

STEP="Dart SDK"
say "Memeriksa Dart SDK..."
if dart_ok; then
  ok "Dart $(dart --version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1) sudah ada"
elif [[ "$SKIP_DART_INSTALL" == 1 ]]; then
  die "--skip-dart-install diberikan tetapi dart tidak memadai"
else
  install_dart
fi

# ---------------------------------------------------------------------------
# 2. Resolusi dependensi workspace.
# ---------------------------------------------------------------------------
cd "$REPO_ROOT"
STEP="supply chain"
say "Verifikasi dependensi dan pin supply-chain..."
command -v python3 >/dev/null 2>&1 ||
  die "python3 diperlukan untuk verifikasi dependensi"
run_logged python3 scripts/verify_deps.py --strict --root .
ok "Audit supply-chain lulus"

STEP="dependensi"
say "dart pub get (workspace)..."
run_logged dart --suppress-analytics pub get
ok "Dependensi ter-resolve"

# ---------------------------------------------------------------------------
# 3. Compile biner release.
# ---------------------------------------------------------------------------
say "Compile biner release (bisa beberapa menit)..."
STEP="compile"
mkdir -p build
run_logged dart --suppress-analytics compile exe apps/tiko/bin/tiko.dart -o build/tiko
ok "build/tiko"
run_logged dart --suppress-analytics compile exe apps/agentd/bin/agentd.dart -o build/agentd
ok "build/agentd"

# ---------------------------------------------------------------------------
# 4. Staging, smoke test, dan pemasangan atomik.
# ---------------------------------------------------------------------------
say "Menyiapkan staging dan smoke test..."
STEP="staging"
mkdir -p "$PREFIX"
PREFIX="$(cd "$PREFIX" && pwd)"
STAGE_DIR="$(mktemp -d "${PREFIX}/.install.XXXXXX")"
BACKUP_DIR="$(mktemp -d "${PREFIX}/.backup.XXXXXX")"
for b in tiko agentd; do
  cp -f "build/$b" "${STAGE_DIR}/$b"
  chmod +x "${STAGE_DIR}/$b"
done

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

STEP="smoke test"
say "Smoke test staging --help (timeout 30s per biner)..."
for b in tiko agentd; do
  run_with_timeout 30 "${STAGE_DIR}/$b" --help >/dev/null 2>&1 ||
    die "biner staging $b gagal smoke --help"
  ok "$b staging --help ok"
done

say "Smoke test daemon loopback..."
smoke_port="${TIKO_SMOKE_PORT:-$((20000 + $$ % 20000))}"
run_logged env \
  AGENTD_BIN="${STAGE_DIR}/agentd" \
  TIKO_BIN="${STAGE_DIR}/tiko" \
  TIKO_SMOKE_PORT="$smoke_port" \
  bash scripts/smoke_agentd.sh
ok "daemon loopback smoke ok"

say "Memasang ke ${PREFIX}..."
STEP="pemasangan"
for b in tiko agentd; do
  if [[ -e "${PREFIX}/$b" || -L "${PREFIX}/$b" ]]; then
    cp -a "${PREFIX}/$b" "${BACKUP_DIR}/$b"
  fi
  INSTALLED+=("$b")
  cp -f "build/$b" "${PREFIX}/$b.new"
  chmod +x "${PREFIX}/$b.new"
  mv -f "${PREFIX}/$b.new" "${PREFIX}/$b"
  ok "${PREFIX}/$b"
done

say "Smoke test binary terpasang..."
for b in tiko agentd; do
  run_with_timeout 30 "${PREFIX}/$b" --help >/dev/null 2>&1 ||
    die "biner terpasang $b gagal smoke --help"
  ok "$b terpasang --help ok"
done

# ---------------------------------------------------------------------------
# 6. Buat `tiko` dikenali.
# ---------------------------------------------------------------------------
# PATH yang diubah di sini TIDAK berlaku di terminal pemanggil. Karena itu
# utamakan tautan di folder yang sudah ada di PATH pengguna.
RELOAD_HINT=""

in_orig_path() { case ":${ORIG_PATH}:" in *":$1:"*) return 0 ;; *) return 1 ;; esac; }

link_into_path() {
  local dir b target ok_all
  for dir in ${TERMUX_PREFIX:+"${TERMUX_PREFIX}/bin"} /usr/local/bin "${HOME}/bin"; do
    in_orig_path "$dir" && [[ -d "$dir" && -w "$dir" ]] || continue
    ok_all=1
    for b in tiko agentd; do
      target="${dir}/$b"
      # Jangan timpa program lain yang bukan tautan buatan kita.
      if [[ -e "$target" || -L "$target" ]] && [[ "$(readlink "$target" 2>/dev/null)" != "${PREFIX}/$b" ]]; then
        ok_all=0
      fi
    done
    [[ "$ok_all" == 1 ]] || continue
    for b in tiko agentd; do ln -sfn "${PREFIX}/$b" "${dir}/$b"; done
    ok "tiko dan agentd langsung bisa dipakai (tautan di ${dir})"
    return 0
  done
  return 1
}

register_rc() {
  local rc added=0 login_rc="${HOME}/.profile" line
  line="export PATH=\"${PREFIX}:\$PATH\""
  [[ -f "${HOME}/.bashrc" ]] || : > "${HOME}/.bashrc"
  [[ -f "$login_rc" ]] || : > "$login_rc"
  for rc in "${HOME}/.bashrc" "${HOME}/.zshrc" "$login_rc"; do
    [[ -f "$rc" ]] || continue
    if ! grep -qsF "$line" "$rc"; then
      printf '\n# Tiko-Agent bin prefix\n%s\n' "$line" >> "$rc"
      added=1
    fi
  done
  [[ "$added" == 1 ]] && ok "PATH ${PREFIX} didaftarkan di shell rc"
  RELOAD_HINT="source ~/.bashrc"
  case "${SHELL:-}" in *zsh) RELOAD_HINT="source ~/.zshrc" ;; esac
}

STEP="PATH"
if in_orig_path "$PREFIX"; then
  ok "${PREFIX} sudah ada di PATH"
elif [[ "$NO_PATH" == 1 ]]; then
  warn "--no-path: ${PREFIX} BELUM di PATH - atur sendiri: export PATH=\"${PREFIX}:\$PATH\""
elif ! link_into_path; then
  register_rc
fi
export PATH="${PREFIX}:${PATH}"

# ---------------------------------------------------------------------------
# 7. Sandbox: diuji benar-benar jalan.
# ---------------------------------------------------------------------------
STEP="sandbox"
bwrap_works() { command -v bwrap >/dev/null 2>&1 && bwrap --ro-bind / / true >/dev/null 2>&1; }
docker_works() { command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; }

if [[ -z "$TERMUX_PREFIX" && "$(uname -s)" == Linux ]] && ! command -v bwrap >/dev/null 2>&1 && ! docker_works; then
  if confirm "Pasang bubblewrap agar tool shell/MCP bisa berjalan aman?"; then
    pkg_install bubblewrap >>"$LOG_FILE" 2>&1 || warn "gagal memasang bubblewrap (lihat $LOG_FILE)"
  fi
fi

if bwrap_works; then
  ok "sandbox OS: bubblewrap berfungsi"
elif docker_works; then
  ok "sandbox OS: docker berfungsi"
else
  warn "sandbox OS tidak berfungsi - tool shell/script/MCP ditolak (fail-closed). Chat tetap jalan."
  if command -v bwrap >/dev/null 2>&1; then
    warn "  bubblewrap terpasang tetapi tidak bisa membuat sandbox di sistem ini"
    warn "  (umum pada proot/Android dan sebagian container)."
  else
    warn "  Pasang bubblewrap atau Docker."
  fi
  warn "  Opsi berisiko: sandbox.allow_host_exec: true di agent.yaml (lihat docs/15)."
fi

# ---------------------------------------------------------------------------
# 8. Panduan awal (hanya terminal interaktif).
# ---------------------------------------------------------------------------
STEP="panduan"
TIKO="${PREFIX}/tiko"

wizard() {
  local choice=""
  printf '\n  Pilih provider awal:\n    1) mock   - coba tanpa model (disarankan untuk tes)\n    2) ollama - model lokal\n    3) atur sendiri lewat menu (API cloud)\n    4) lewati\n'
  read -r -p "  ? Pilihan [1] " choice || return 0
  case "${choice:-1}" in
    1) "$TIKO" setup --provider mock --smoke || warn "setup mock gagal" ;;
    2) "$TIKO" setup --provider ollama || warn "setup ollama gagal (pastikan Ollama berjalan)" ;;
    3) "$TIKO" settings || warn "menu pengaturan ditutup dengan galat" ;;
    *) return 0 ;;
  esac
  if confirm "Periksa kesehatan (tiko doctor)?"; then
    "$TIKO" doctor || warn "doctor melaporkan masalah (lihat di atas)"
  fi
  if confirm "Mulai chat sekarang?"; then
    "$TIKO" chat || true
  fi
}

printf '\nInstalasi selesai.\n'
if interactive; then
  wizard
fi
printf '\nPerintah berikutnya:\n'
[[ -n "$RELOAD_HINT" ]] && printf '  %s    # WAJIB dulu di terminal ini (atau buka terminal baru)\n' "$RELOAD_HINT"
printf '  tiko setup --provider mock\n  tiko doctor\n  tiko chat\n'
printf '\nProvider cloud: lihat INSTALL.md. Log instalasi: %s\n' "$LOG_FILE"
