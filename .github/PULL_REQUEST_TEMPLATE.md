<!-- Checklist ini menegakkan aturan higiene docs/08 dan AGENTS.md.
     Kotak yang relevan wajib dicentang sebelum review. -->

## Ringkasan
- Jelaskan perubahan dan motivasinya (bug? fitur? refactor?)

## Perilaku user-visible?
- [ ] Ya — entri `CHANGELOG.md` bagian `Unreleased` sudah ditambahkan
- [ ] Ya — mengubah kontrak JSON CLI/daemon/GUI: skema dipin di
      `packages/agent_gateway/test/http_api_gui_contract_test.dart`
      atau fixture setara ikut diperbarui
- [ ] Tidak (internal: docs/test/CI/refactor)

## Higiene wajib
- [ ] `dart analyze` / `flutter analyze --fatal-warnings` nol untuk setiap paket yang disentuh
- [ ] Tes baru/terbarui deterministik (waktu tersuntik, server loopback — lihat AGENTS.md)
- [ ] Catch kosong diberi label `// best-effort` (`python3 scripts/audit_empty_catch.py .`)
- [ ] Bila menambah fitur: entri `docs/` + paritas `docs/00-INDEX.md` (`scripts/audit_docs_index.py .`)
- [ ] Bila menambah string UI: kunci ARB `id` dan `en` berparitas
- [ ] `git checkout -- config/agent.yaml` sebelum commit (perintah `tiko` memutasi file ini)

## Verifikasi
- Perintah yang dijalankan dan hasilnya
