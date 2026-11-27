# AyfaDestek

Ayfa Bilgisayar uzak destek programı — [ayfabilgisayar.com/uzakdestek](https://ayfabilgisayar.com/uzakdestek/)

AyfaDestek, açık kaynaklı [RustDesk](https://github.com/rustdesk/rustdesk) 1.5.3 üzerine kurulmuş,
değiştirilmiş bir sürümdür ve RustDesk ile aynı lisansla, **GNU AGPL-3.0** ile dağıtılır.

## Bu depoda neler var
- `ayfa/yama.py` — RustDesk 1.5.3 kaynak koduna uygulanan değişiklikler:
  uygulama adı ve simgeleri, bağlantı sunucusu ayarları, lisans denetimi.
- `ayfa/kaynak/ayfa_lisans.rs` — gelen/giden bağlantılar için lisans denetimi (Rust).
- `ayfa/kaynak/ayfa_lisans_kapisi.dart` — lisans etkinleştirme ekranı (Flutter).
- `.github/workflows/ayfa-derle.yml` — Windows ve Android derlemesi. Kaynak kod doğrudan
  `rustdesk/rustdesk@1.5.3` adresinden alınır ve `ayfa/yama.py` uygulanır.

## Derleme
Actions → **AyfaDestek Derle (Windows + Android)** → Run workflow.
Android imzası için `ANDROID_SIGNING_KEY`, `ANDROID_ALIAS`, `ANDROID_KEY_STORE_PASSWORD`,
`ANDROID_KEY_PASSWORD` secret'ları gerekir.

Tam kaynak kodu: RustDesk 1.5.3 + bu depodaki değişiklikler.
