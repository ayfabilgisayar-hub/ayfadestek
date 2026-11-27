#!/usr/bin/env python3
"""AyfaDestek yaması: RustDesk 1.5.3 kaynak koduna Ayfa markasını, sunucu ayarlarını
ve lisans denetimini uygular.

Kullanım (RustDesk kaynak klasörünün kökünde):
    python3 <yol>/ayfa/yama.py

GitHub Actions bunu her derlemede otomatik çalıştırır. Bir değişiklik bulunamazsa
(ör. RustDesk sürümü değiştiyse) hata verip durur; sessizce eksik derleme yapmaz.
"""
import json
import os
import re
import shutil
import sys

# Windows derleme makinesinde konsol cp1252 olabilir; Türkçe çıktı için UTF-8'e zorla
for _akis in (sys.stdout, sys.stderr):
    try:
        _akis.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

AYFA = os.path.dirname(os.path.abspath(__file__))
KOK = os.getcwd()
A = json.load(open(os.path.join(AYFA, "ayfa.json"), encoding="utf-8"))


def oku(yol):
    with open(os.path.join(KOK, yol), encoding="utf-8", newline="") as f:
        return f.read()


def yaz(yol, icerik):
    with open(os.path.join(KOK, yol), "w", encoding="utf-8", newline="") as f:
        f.write(icerik)


def degistir(yol, eski, yeni, adet=1, regex=False):
    s = oku(yol)
    if "\r\n" in s and not regex:
        # Windows'ta git dosyaları CRLF satır sonlarıyla çıkarabilir
        eski = eski.replace("\r\n", "\n").replace("\n", "\r\n")
        yeni = yeni.replace("\r\n", "\n").replace("\n", "\r\n")
    if yeni and (yeni in s) and not regex:
        print(f"  = {yol}: zaten uygulanmış")
        return
    if regex:
        s2, n = re.subn(eski, yeni, s)
    else:
        n = s.count(eski)
        s2 = s.replace(eski, yeni)
    if n < 1 or (adet and n != adet):
        sys.exit(f"HATA: {yol} içinde beklenen metin bulunamadı ({n} adet): {eski[:80]!r}")
    yaz(yol, s2)
    print(f"  + {yol}: {n} değişiklik")


def main():
    if not os.path.exists(os.path.join(KOK, "libs/hbb_common/src/config.rs")):
        sys.exit("HATA: RustDesk kaynak kökünde çalıştırın (libs/hbb_common alt modülü de indirilmiş olmalı).")
    ad = A["uygulama_adi"]
    print(f"AyfaDestek yaması uygulanıyor -> {KOK}")

    # 1) Sunucu, anahtar ve uygulama adı
    cfg = "libs/hbb_common/src/config.rs"
    degistir(cfg, r'pub const RENDEZVOUS_SERVERS: &\[&str\] = &\[[^\]]*\];',
             f'pub const RENDEZVOUS_SERVERS: &[&str] = &["{A["baglanti_sunucusu"]}"];', regex=True)
    degistir(cfg, r'pub const RS_PUB_KEY: &str = "[^"]*";',
             f'pub const RS_PUB_KEY: &str = "{A["sunucu_acik_anahtar"]}";', regex=True)
    degistir(cfg, 'pub static ref APP_NAME: RwLock<String> = RwLock::new("RustDesk".to_owned());',
             f'pub static ref APP_NAME: RwLock<String> = RwLock::new("{ad}".to_owned());')

    # 2) Rust lisans modülü
    rs = open(os.path.join(AYFA, "kaynak/ayfa_lisans.rs"), encoding="utf-8").read()
    rs = rs.replace("__AYFA_LISANS_ACIK_ANAHTAR__", A["lisans_acik_anahtar"])
    yaz("src/ayfa_lisans.rs", rs)
    print("  + src/ayfa_lisans.rs eklendi")
    degistir("src/lib.rs", "\nmod client;\n", "\nmod client;\npub mod ayfa_lisans;\n")

    # 3) Giden bağlantı: teknisyen lisansı şart
    degistir("src/client.rs",
             "        debug_assert!(peer == interface.get_id());\n        interface.update_direct(None);",
             "        debug_assert!(peer == interface.get_id());\n"
             "        if let Err(e) = crate::ayfa_lisans::giden_izinli_async().await {\n"
             "            bail!(e);\n"
             "        }\n"
             "        interface.update_direct(None);")

    # 4) Gelen bağlantı: geçerli lisans şart
    degistir("src/server/connection.rs",
             "            if !self.check_login_scope(&lr).await {\n                return false;\n            }\n",
             "            if !self.check_login_scope(&lr).await {\n                return false;\n            }\n"
             "            if let Err(e) = crate::ayfa_lisans::gelen_izinli() {\n"
             "                self.send_login_error(e).await;\n"
             "                return false;\n"
             "            }\n")

    # 4b) Windows kurulumu: kopyalanan rustdesk.exe'yi "<uygulama_adi>.exe" yap.
    # RustDesk 1.5.3'te update_me bunu rename_exe_cmd ile yapıyor ama install_me yapmıyor;
    # uygulama adı "RustDesk" değilse kurulum "AyfaDestek.exe bulunamıyor" hatası verir.
    win = "src/platform/windows.rs"
    degistir(win,
             "{copy_exe}\nreg add {subkey} /f\n",
             "{copy_exe}\n{rename_exe}\nreg add {subkey} /f\n")
    degistir(win,
             "        copy_exe = copy_exe_cmd(&src_exe, &exe, &path)?,\n"
             "        import_config = get_import_config(&exe),\n",
             "        copy_exe = copy_exe_cmd(&src_exe, &exe, &path)?,\n"
             "        rename_exe = rename_exe_cmd(&src_exe, &path)?,\n"
             "        import_config = get_import_config(&exe),\n")

    # 5) Flutter lisans ekranı
    dart = open(os.path.join(AYFA, "kaynak/ayfa_lisans_kapisi.dart"), encoding="utf-8").read()
    dart = (dart.replace("__AYFA_LISANS_API__", A["lisans_api"].rstrip("/"))
                .replace("__AYFA_DESTEK_SITESI__", A["destek_sitesi"])
                .replace("__AYFA_FIRMA_BILGISI__", A["firma_bilgisi"]))
    yaz("flutter/lib/ayfa_lisans_kapisi.dart", dart)
    print("  + flutter/lib/ayfa_lisans_kapisi.dart eklendi")
    m = "flutter/lib/main.dart"
    degistir(m, "import 'package:flutter/material.dart';\n",
             "import 'package:flutter/material.dart';\nimport 'package:flutter_hbb/ayfa_lisans_kapisi.dart';\n")
    degistir(m,
             "          home: isDesktop\n"
             "              ? const DesktopTabPage()\n"
             "              : isWeb\n"
             "                  ? WebHomePage()\n"
             "                  : HomePage(),\n",
             "          home: AyfaLisansKapisi(\n"
             "              child: isDesktop\n"
             "                  ? const DesktopTabPage()\n"
             "                  : isWeb\n"
             "                      ? WebHomePage()\n"
             "                      : HomePage()),\n")

    # 6) Android adı, paket kimliği ve simge arka planı
    degistir("flutter/android/app/src/main/AndroidManifest.xml", 'android:label="RustDesk"', f'android:label="{ad}"')
    degistir("flutter/android/app/src/main/AndroidManifest.xml", 'android:label="RustDesk Input"', f'android:label="{ad} Giriş"')
    degistir("flutter/android/app/build.gradle", 'applicationId "com.carriez.flutter_hbb"',
             f'applicationId "{A["android_paket"]}"')
    degistir("flutter/android/app/src/main/res/values/ic_launcher_background.xml",
             '<color name="ic_launcher_background">#ffffff</color>',
             '<color name="ic_launcher_background">#0B5FFF</color>')

    # 7) Windows dosya bilgisi
    rc = "flutter/windows/runner/Runner.rc"
    degistir(rc, '"RustDesk Remote Desktop"', f'"{ad} - Ayfa Bilgisayar Uzak Destek"')
    degistir(rc, 'VALUE "ProductName", "RustDesk"', f'VALUE "ProductName", "{ad}"')

    # 8) Simgeler
    simge = os.path.join(AYFA, "simge")
    n = 0
    for kok, _, dosyalar in os.walk(simge):
        for d in dosyalar:
            kaynak = os.path.join(kok, d)
            hedef = os.path.join(KOK, os.path.relpath(kaynak, simge))
            if not os.path.exists(os.path.dirname(hedef)):
                continue
            shutil.copyfile(kaynak, hedef)
            n += 1
    print(f"  + {n} simge dosyası kopyalandı")
    print("AyfaDestek yaması tamam.")


if __name__ == "__main__":
    main()
