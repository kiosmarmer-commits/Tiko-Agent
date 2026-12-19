# 59 — Auto-Tune Heuristik Fitur Orkestra (2026-12)

> **Arsip bernomor — bukan status HEAD.** Isi di bawah mempertahankan catatan pada tanggal pembuatannya. Untuk status implementasi, wiring, dan batasan working tree terkini, baca [indeks status](00-INDEX.md#status-audit-working-tree--2026-12-19) serta source/test. Klaim historis di dokumen ini tidak otomatis berlaku untuk HEAD.


## Ringkasan

Sebelumnya, semua fitur orkestra bernilai tambah (re-plan, mailbox peer,
team of teams, verify paralel, plan-then-execute) adalah **knob default-off**
yang hanya bisa diaktifkan manual oleh operator lewat config. Analisis sesi
2026-12 menunjukkan gap: **AI agent tidak punya jalur untuk memakai fitur
tersebut secara otomatis saat dibutuhkan** — ia hanya bisa memakai fitur yang
sudah dinyalakan, dan tidak bisa menyalakan sendiri (by design, fail-closed).

Dokumen ini mendefinisikan **auto-tune heuristik**: lapis elevasi otomatis
di ATAS knob operator (bukan penggantinya), mengikuti pola yang sudah
terbukti di repo — `adversarial_twin.auto_on_high_risk` (fase 55) dan
`tool_maker.auto_enabled` (fase 50, LATM/CREATOR).

## Desain — invarian yang dijaga

1. **Default off dua lapis.** Master `autotune.enabled: false` DAN tiap
   sub-flag fitur `false`. Tanpa keduanya, tuner pasif total dan tool
   `autotune` tidak terdaftar (LLM tidak punya jalur elevasi apa pun).
2. **Whitelist non-keamanan.** Hanya 5 fitur yang dapat di-elevate:
   `team_replan`, `team_mailbox`, `team_nested`, `team_verify_concurrent`,
   `plan_execute`. Knob keamanan (`sandbox_allow_host_exec`,
   `allow_private_network`, `mcp_allow_flagged_tools`,
   `skills_auto_install_deps`, dll.) **tidak tersentuh** — nama tidak
   dikenal ditolak jujur.
3. **Operator selalu menang.** Fitur yang sudah on via config tidak
   dikandidatkan (tidak memboroskan budget); `maxReplans` config > 0 tidak
   pernah ditimpa nilai elevate.
4. **In-memory per sesi runtime.** Elevasi tidak pernah persist ke config;
   restart mengembalikan default. Mid-turn tidak diubah (kontrak
   `agent_config_api.dart` tetap berlaku).
5. **Budget + cooldown.** `max_activations_per_session` (default 8, 1..64)
   dan `cooldown_sec` per fitur (default 300, 0..86400) mencegah aktivasi
   berulang yang membakar token.
6. **Jujur & never-raises.** Setiap aktivasi/skip memancarkan event
   `team.autotune` / `team.autotune_skipped` dengan alasan + bukti
   eksplisit; kegagalan tuner tidak pernah menggagalkan run tim.

## Mekanisme

### Heuristik deterministik (tanpa LLM)

| Sinyal | Kandidat | Contoh bukti |
|---|---|---|
| Run tim sebelumnya gagal (`recordTeamRun`) | `team_replan` | "run tim sebelumnya gagal (2/5 node)" |
| Goal multi-tahap (≥2 kata kunci `lalu/kemudian/langkah/tahap/step`) atau >600 char | `team_replan` | "goal multi-tahap (2 sinyal langkah)" |
| Kata kunci kolaborasi (`diskusikan/koordinasi/saling/...`) | `team_mailbox` | 'sinyal kolaborasi: "diskusikan"' |
| Kata kunci tim-nested (`subtim/modul besar/banyak modul/...`) | `team_nested` | 'sinyal tim-nested: "subtim"' |
| Goal menyebut verifikasi (`verifikasi/verify/uji/...`) | `team_verify_concurrent` | 'goal menyebut verifikasi: "uji"' |

### Jalur LLM eksplisit — tool `autotune`

Bila master on, tool `autotune` (risk low, fail-closed) terdaftar:

- `action: "status"` → JSON stats jujur (whitelist, budget terpakai,
  cooldown, riwayat run terakhir, permintaan tertunda).
- `action: "request", feature, reason` → permintaan elevasi; diterima hanya
  bila fitur ada di whitelist operator; else pesan `gagal: ...` jujur.

`plan_execute` di-elevate **per turn** di jalur chat utama (scaffold rencana
docs/53 menyala untuk turn berikutnya) bila operator whitelist
`autotune.plan_execute: true` ATAU LLM meminta via tool. Fitur tim
di-elevate **per run** di `runBotTeam`.

## Konfigurasi (semua default off)

```yaml
autotune:
  enabled: true            # master — tanpa ini semua pasif
  team_replan: true        # whitelist per fitur
  team_mailbox: true
  team_nested: false
  team_verify_concurrent: true
  plan_execute: true
  max_activations_per_session: 8   # 1..64
  cooldown_sec: 300                # 0..86400
  team_replan_max_elevated: 1      # 1..2
```

## Wiring

- `FeatureAutoTuner` (`packages/tiko_runtime/lib/src/feature_autotune.dart`)
  — stateful per `TikoRuntime` (`late final autoTuner`, null bila off).
- `runBotTeam` — evaluasi sebelum konstruksi `BotTeamRunner`; elevasi via
  fungsi murni `effectiveTeamReplanMax`/`effectiveTeamFlag` (operator menang);
  event jujur; `recordTeamRun` setelah run sebagai sinyal run berikutnya.
- `TikoRuntime` jalur chat — `planThenExecute: config.agentPlanThenExecute ||
  autoPlanExecuteActive` di `defaultConfig`.
- Registrasi `AutoTuneTool` hanya bila `cfg.autoTune.enabled`.

## Batasan v1 (jujur)

- Heuristik berbasis kata kunci — tidak memahami semantik; false positive
  hanya berakibat elevasi fitur non-keamanan yang tetap bounded budget.
- Elevasi tidak lintas-proses (multi daemon tidak berbagi state) dan tidak
  adaptif antar-sesi (belum ada persistence).
- `plan_execute` elevate menyala untuk seluruh turn berikutnya sampai
  restart/reset — belum ada auto-off per turn.

## Referensi

- Latasi otonom tool & self-configuration: LATM (Wang et al., 2023,
  arXiv:2305.17126), CREATOR (Qian et al., 2023, arXiv:2305.14318),
  SkillWeaver (2024, arXiv:2404.17770).
- Auto-activation berbasis heuristik risiko: pola guardian/high-risk routing
  (AdversarialTwin `auto_on_high_risk`, fase 55 repo ini).
- Budget & cooldown sebagai safety for autonomous feature use: MAST
  (arXiv:2503.13657) — failure taxonomy; capacitated autonomy (Cemri et al.,
  2025).
