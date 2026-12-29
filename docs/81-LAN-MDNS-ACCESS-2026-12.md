# 81 — Akses LAN via Nama (tiko.local, mDNS) (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


Opsi C dari analisis akses dashboard tanpa IP: perangkat lain di jaringan
(HP/laptop) membuka `http://tiko.local:8787` — nama di-resolv via mDNS,
bukan diketik IP. Konvensi tetap: additive-only, fail-closed, opt-in
default-off, tanpa dependency baru.

## 1. Kenapa butuh perubahan kode

Dua lapis keamanan lama hanya mengizinkan loopback (docs/07, B-08 anti
DNS-rebinding):

- `_hostAllowed` — Host header di luar loopback/bind → **421**.
- `_originAllowed` — Origin cookie UI di luar loopback/bind → **401**.

Bind non-loopback sebelumnya juga tidak berfungsi: `0.0.0.0` tidak pernah
cocok dengan Host header nyata. Dan cookie UI diterbitkan otomatis saat
index dilayani — di LAN ini berarti dashboard terbuka tanpa token untuk
seisi jaringan; kini ada gerbang eksplisit.

## 2. Desain

### 2.1 Config (semua default fail-closed)

```yaml
api:
  host: "0.0.0.0"            # atau env API_HOST=0.0.0.0 (env menang)
  allowed_hosts: ["tiko.local"]   # Host/Origin tambahan yang diizinkan
  mdns: true                  # announce hostname via mDNS (opt-in)
  mdns_hostname: "tiko.local" # default tiko.local
  ui_cookie_lan: false        # GERBANG: cookie UI otomatis di LAN (lihat §3)
```

Env `API_ALLOWED_HOSTS` (dipisah koma) digabung dengan
`api.allowed_hosts`. Hostname dinormalisasi (lowercase, tanpa port,
trailing dot dibuang).

### 2.2 Host/Origin allowlist (gateway)

- Loopback + bind host: selalu diizinkan (perilaku lama).
- `allowed_hosts`: diizinkan pada Host **dan** Origin.
- Saat bind non-loopback: **IP LAN milik mesin** diizinkan juga
  (`NetworkInterface.list()`, cache 60s, injectable untuk test) —
  perangkat tetap bisa akses via IP.
- Host asing tetap 421; Origin asing tetap 401 — anti DNS-rebinding tidak
  longgar, hanya daftar yang operator tetapkan.

### 2.3 Gerbang cookie UI (`api.ui_cookie_lan`, default false)

- Bind loopback: cookie diterbitkan seperti biasa (perilaku lama).
- Bind non-loopback: cookie **tidak** diterbitkan kecuali
  `ui_cookie_lan: true`. Tanpa gerbang, perangkat LAN wajib memakai
  bearer token (GUI punya kolom token di settings).
- Dengan gerbang: cookie hanya diterbitkan melalui listener HTTPS. HTTP
  non-loopback tetap memakai bearer token dan tidak menerbitkan cookie.
  Aktifkan hanya pada jaringan yang dipercaya; jangan pada jaringan publik/kantor.

### 2.4 mDNS responder (pure Dart, tanpa dependency)

`MdnsResponder` (`tiko_runtime/lib/src/mdns_responder.dart`): UDP
multicast 224.0.0.251:5353 (`RawDatagramSocket`, reuseAddress+reusePort,
joinMulticast), subset RFC 6762:

- **Announce**: A record `mdns_hostname` → semua IP LAN non-loopback,
  kelas IN + cache-flush, TTL 120s; ulang tiap 45s dan saat di-query.
- **Jawab query**: A (1) / ANY (255) untuk hostname; AAAA/PTR/hostname
  lain diabaikan; compression pointer di QNAME → diabaikan (fail-honest).
- **Best-effort**: port terpakai (avahi jalan) atau permission ditolak →
  pesan jujur ke stderr, daemon tetap hidup, akses via IP/hosts manual.
- Announce loopback-only bind → tidak dimulai + warning (bind loopback
  tidak bisa dijangkau LAN, meng-announce hanya menyesatkan).

Pemecah nama di sisi klien: Android (native mDNS), Windows 10+ (native),
iOS/macOS (Bonjour), Linux (systemd-resolved/avahi). Bila perangkat tidak
mendukung, tambahkan entri hosts manual di perangkat tersebut.

## 3. Cara pakai

1. Set di `config/agent.yaml`:
   ```yaml
   api:
     host: "0.0.0.0"
     allowed_hosts: ["tiko.local"]
     mdns: true
   ```
2. Restart daemon. Log akan mencetak `mDNS: tiko.local di-announce di LAN`.
3. Dari HP/laptop lain (Wi-Fi yang sama): buka `http://tiko.local:8787`.
4. Masukkan bearer token (tersimpan di `data/api.token`) di settings GUI.
   Cookie otomatis tanpa token hanya tersedia melalui HTTPS dengan
   `ui_cookie_lan: true`; HTTP LAN tidak menerbitkan cookie.
5. URL tanpa port (`http://tiko.local`) butuh reverse proxy di port 80 —
   di luar Tiko (Caddy: `tiko.local { reverse_proxy 127.0.0.1:8787 }`).

## 4. Keamanan — jujur soal batas

- **LAN = boundary baru.** Semua endpoint API yang tadinya hanya loopback
  kini terjangkau siapa pun di jaringan yang bisa meresolv/temukan IP.
  RBAC API key (`TIKO_API_KEYS`, docs/27) dan permission gate tetap
  berlaku, tetapi permukaan serangan bertambah — aktifkan hanya di
  jaringan yang dipercaya.
- mDNS A record tidak terautentikasi (DNS spoofing di LAN mungkin);
  bearer token via HTTP tetap berisiko — untuk HTTPS di LAN, pakai reverse
  proxy dengan sertifikat (di luar scope Tiko). Cookie UI hanya diterbitkan
  melalui listener HTTPS.
- mDNS responder ini subset minimal: tanpa probe/konflik RFC 6762 penuh
  dan tanpa PTR/SRV (`_http._tcp`) — cukup untuk resolv nama; discovery
  layanan (muncul di daftar "printer/airplay") tidak diiklankan.
- `assetGetProvider` (docs/80): GET aset publik kini juga bisa diakses
  LAN saat bind non-loopback — id sha256 tetap unguessable.

## 5. Test

- `http_api_lan_host_test.dart` (gateway): Host tiko.local/IP LAN/loopback
  diterima; host asing 421; default tanpa config tetap 421; HTTP LAN tidak
  menerbitkan cookie meski `ui_cookie_lan` aktif, sedangkan loopback tetap
  kompatibel; Origin asing 401; normalisasi multi-host.
- `http_api_secure_cookie_test.dart` — round-trip CA lokal membuktikan
  cookie LAN hanya diterbitkan melalui HTTPS dan memiliki atribut `Secure`.
- `mdns_responder_test.dart`: byte-level response (flags AA, QDCOUNT,
  RDATA IPv4, loopback difilter, label tanpa compression), parse query
  (A/ANY dijawab, AAAA/PTR/hostname lain/response packet/pointer ditolak).
- `tiko_config_lan_test.dart`: parse 5 knob + default fail-closed +
  normalisasi (lowercase, trailing dot, kosong → fallback).
