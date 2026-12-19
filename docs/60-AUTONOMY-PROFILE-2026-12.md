# docs/60 — Autonomy Profile: "Autopilot Terjaga" (God Mode dengan Pengaman Minimum)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


**Tanggal:** Desember 2026
**Status:** diimplementasikan (PR draft), **default off** — tanpa `autonomy.profile: autopilot`, perilaku runtime 100% identik dengan sebelumnya.

---

## 1. Ringkasan

Satu keputusan operator di config menyalakan **seluruh paket otonomi** sekaligus, sehingga AI dapat: menerima tugas (autopilot misi) → merencanakan → mengeksekusi **tanpa meminta konfirmasi user** → memverifikasi → memperbaiki diri → **melaporkan hasil secara otomatis** — sambil tetap bisa di-rem satu perintah (ESTOP) dan tidak bisa menyentuh kredensial.

```yaml
# Config operator — satu-satunya tempat otonomi bisa disetel.
autonomy:
  profile: autopilot          # off (default) | autopilot
  godmode: true               # operator-only: tool high-risk juga auto
  report_channel: "telegram:ops"   # hint kanal laporan (opsional)
  max_missions_per_cycle: 3   # budget misi per tick (1..5, default 2)
  tool_maker_per_day: 6       # budget tool otonom per hari (1..20, default 6)
  team_replan_max: 2          # replan orkestra saat profil aktif (1..2)
```

## 2. Prinsip Desain

1. **Dua lapis, fail-closed.** `profile: 'off'` (default) = nol perubahan perilaku. Nilai invalid → fallback default, tidak pernah throw.
2. **Operator-only.** Section `autonomy.*` **tidak ada** di whitelist REST/tool config (`AgentConfigApi.whitelist`) — LLM tidak punya jalur menaikkan otonomi dirinya. Diuji eksplisit.
3. **Operator menang.** Fitur yang sudah diset eksplisit (`mission_autopilot.enabled`, `tool_maker.auto_enabled`, `autotune.*`, `agent.team_replan_max`) tidak ditimpa profil; profil hanya mengisi yang masih default.
4. **Bukan tak terbatas.** Budget profil lebih longgar dari default tapi tetap ter-clamp; ESTOP, cooldown, circuit breaker, dan audit tidak pernah dimatikan.
5. **Deny-list kredensial tak bisa dinegosiasikan.** Tool `secret_broker` **tidak pernah** di-auto walau godmode (hard-coded di `MatrixPermissionGate`).

## 3. Apa yang Dinyalakan Profil `autopilot`

| Fitur | Titik wiring | Budget profil |
|---|---|---|
| Mission autopilot (scan→klaim→eksekusi) | konstruksi engine `TikoRuntime` | `max_missions_per_cycle` |
| Tool-maker auto-trigger (LATM) | registrasi `ToolMakerAutoTrigger` | `tool_maker_per_day`/hari |
| SWE pipeline (`swe_fix`) | gate registrasi tool | — |
| Plan-then-execute per turn | `chatWithStatus` scaffold | — |
| Orkestra tim penuh (re-plan, mailbox, nested, verify paralel) | `runBotTeam` | `team_replan_max` |
| Auto-tune whitelist penuh + tool `autotune` | `FeatureAutoTuner` | budget autotune config |
| Check-in proaktif | registrasi engine + tool | cap anti-spam config |
| Permission mode → `auto` (ask/guided dinaikkan; `deny` tetap deny) | `_mode` | — |

**Laporan otomatis** (`report.ready`): event baru setelah run tim (`bot_team.dart`) dan eksekusi misi sukses/gagal (`mission_executor.dart`), berisi sumber, id, sukses, ringkasan ter-cap 500 char, dan hint `channel` bila `report_channel` diset. Host/webhook (`webhook_outbound`) yang mendengarkan event ini menjadi jalur push laporan.

## 4. Sub-knob `godmode` (operator-only) — Penjelasan Jujur

Tanpa godmode, profil autopilot sudah membuat tool low/medium berjalan tanpa konfirmasi (mode `auto`). Yang masih terjaga oleh gate (`agent_security/lib/src/permission_gate.dart`):

| Guard | Perilaku dengan godmode |
|---|---|
| Tool high-risk | **Auto** — ter-audit via counter `highRiskAutoAllowed` + reason `'godmode: …'` |
| Tool kredensial (`secret_broker`) | **Tetap deny** — tidak bisa dinegosiasikan |
| Shell allowlist operator + metacharacter | **Tetap berlaku** — perintah di luar allowlist tidak pernah di-auto |
| Risk `critical` | **Tetap konfirmasi dua langkah** (keputusan desain aman; mesin otonom tanpa titik rem pada kelas aksi paling destruktif terbukti tidak andal — lihat referensi) |
| Sesi tainted (anti prompt-injection, C-03) | Tetap auto (ter-audit) — kompromi sadar: tanpa ini, membaca web mana pun memicu konfirmasi selamanya. KECUALI tool risk `critical`: konfirmasi dua langkah tetap berlaku walau sesi tainted (invarian §4/§5) |
| ESTOP | **Tetap menahan semua** pekerjaan latar |

Alasan godmode tetap butuh profil aktif (dua lapis): satu flag `godmode` tanpa konteks profil terlalu mudah dinyalakan tanpa sadar.

## 5. Invarian (diverifikasi test)

1. Profil off → semua helper `AutonomyProfile` mengembalikan perilaku lama persis.
2. `godmode: true` tanpa profil → tidak aktif (dua lapis).
3. Fitur operator eksplisit selalu menang atas profil.
4. `autonomy.*` tidak ada di whitelist REST config.
5. Deny-list kredensial tidak pernah auto; critical tidak pernah auto.
6. Budget invalid → fallback default (fail-closed, tanpa throw).

## 6. Batasan v1 (jujur)

- **Perubahan section `autonomy:` butuh restart.** Engine misi autopilot dan auto-tuner adalah snapshot `late final` saat runtime dibangun (dibaca sekali dari config); mengubah config via REST/API TIDAK memengaruhi runtime yang sudah berjalan. Restart daemon (agentd/CLI) diperlukan agar nilai baru aktif.
- Listener `report.ready` di agentd (`apps/agentd/bin/agentd.dart`): setiap event di-log terstruktur ke stdout (source, success, title, summary ter-potong) — selalu aktif. Delivery ke kanal chat (Telegram/dll.) HANYA bila event membawa `channel` + `session_id` non-kosong; agentd tidak pernah membuat session palsu. Saat ini event `report.ready` dari bot_team/mission_executor TIDAK membawa `session_id`, sehingga delivery kanal via listener ini tidak terjadi — jalur delivery penuh tetap `webhook_outbound` (di bawah).
- Delivery `report.ready` ke kanal chat nyata bergantung host (pola yang sama dengan check-in proaktif: `send`/delivery adalah tugas pendengar event host). Dengan `webhook_outbound` terkonfigurasi, push laporan bekerja penuh tanpa host tambahan.
- Check-in proaktif tetap berbudget anti-spam config (`max_per_session_per_day`), tidak dinaikkan profil.
- Tidak ada elevasi lintas-proses (autotune tetap in-memory per runtime).
- Heuristik auto-tune tetap berbasis kata-kunci (docs/59 §batasan).

## 7. Referensi

- TheAgentCompany — arXiv:2412.14161 (agent terbaik 24–30% task otonom; justifikasi budget + titik rem).
- MAST — arXiv:2503.13657 (taksonomi kegagalan cascade multi-agent; justifikasi deny-list + audit).
- ReAct — arXiv:2210.03629; Reflexion — arXiv:2303.11366; Voyager — arXiv:2305.16291 (loop eksekusi-refleksi-skill yang profil ini nyalakan sekaligus).
- SWE-agent — arXiv:2405.15793 (eksekusi SWE otonom end-to-end).
- MetaGPT — arXiv:2308.00352; AutoGen — arXiv:2308.08155 (orkestra tim yang diangkat profil).
