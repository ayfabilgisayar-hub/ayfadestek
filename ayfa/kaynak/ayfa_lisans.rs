// AyfaDestek lisans denetimi (Ayfa Bilgisayar)
//
// Lisans jetonu ayfabilgisayar.com lisans sunucusu tarafından Ed25519 ile imzalanır:
//   base64( imza(64 bayt) || json )
// json: {"v":1,"lic":"AYFA-...","tur":"teknisyen|musteri","cihaz":"<ID>","ad":"...","verilis":..,"bitis":..}
//
// - Gelen bağlantılar (bu cihaza bağlanılması): geçerli herhangi bir lisans gerekir.
// - Giden bağlantılar (bu cihazdan başka cihaza bağlanma): "teknisyen" lisansı gerekir.
//
// Jeton, uygulamanın "ayfa-lisans" seçeneğinde saklanır; Flutter arayüzündeki lisans ekranı
// tarafından yazılır ve düzenli olarak yenilenir.

use hbb_common::{
    base64::{engine::general_purpose::STANDARD, Engine as _},
    config::Config,
    log,
    sodiumoxide::crypto::sign,
};
use serde_derive::Deserialize;

pub const SECENEK: &str = "ayfa-lisans";

// yama.py bu değeri ayfa.json içindeki "lisans_acik_anahtar" ile değiştirir.
const ACIK_ANAHTAR: &str = "__AYFA_LISANS_ACIK_ANAHTAR__";

#[derive(Debug, Deserialize, Clone)]
pub struct Lisans {
    #[serde(default)]
    pub lic: String,
    #[serde(default)]
    pub tur: String,
    #[serde(default)]
    pub cihaz: String,
    #[serde(default)]
    pub ad: String,
    #[serde(default)]
    pub bitis: i64,
}

fn simdi() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

/// Jetonu doğrular ve çözer. Hata durumunda kullanıcıya gösterilecek Türkçe mesaj döner.
pub fn coz(jeton: &str, cihaz_id: &str) -> Result<Lisans, String> {
    let jeton = jeton.trim();
    if jeton.is_empty() {
        return Err("AyfaDestek lisansı etkinleştirilmemiş. Lütfen lisans kodunuzu girin.".to_owned());
    }
    let gecersiz = || "AyfaDestek lisansı geçersiz. Lütfen lisansı yeniden etkinleştirin.".to_owned();
    let pk_bayt = STANDARD.decode(ACIK_ANAHTAR).map_err(|_| gecersiz())?;
    let pk = sign::PublicKey::from_slice(&pk_bayt).ok_or_else(gecersiz)?;
    let veri = STANDARD.decode(jeton).map_err(|_| gecersiz())?;
    let mesaj = sign::verify(&veri, &pk).map_err(|_| gecersiz())?;
    let l: Lisans = serde_json::from_slice(&mesaj).map_err(|_| gecersiz())?;
    if l.cihaz.is_empty() || l.cihaz != cihaz_id {
        return Err("AyfaDestek lisansı bu cihaza ait değil. Lütfen lisansı yeniden etkinleştirin.".to_owned());
    }
    if l.bitis < simdi() {
        return Err(
            "AyfaDestek lisans doğrulamasının süresi doldu. Programı internete bağlıyken açın veya Ayfa Bilgisayar ile iletişime geçin."
                .to_owned(),
        );
    }
    Ok(l)
}

/// Bu cihaza gelen bağlantı kabul edilebilir mi? (sunucu/servis tarafında çağrılır)
pub fn gelen_izinli() -> Result<Lisans, String> {
    let sonuc = coz(&Config::get_option(SECENEK), &Config::get_id());
    if let Err(e) = &sonuc {
        log::warn!("AyfaDestek: gelen baglanti reddedildi: {}", e);
    }
    sonuc
}

/// Servisteki cihaz kimliğini IPC ile async olarak sorar (Flutter'daki mainGetMyId ile aynı kaynak).
/// Not: crate::ipc::get_config / get_id #[tokio::main] ile senkrondur; async bağlamda
/// çağrılırsa iç içe çalışma ortamı hatası verir, bu yüzden IPC doğrudan kullanılır.
#[cfg(not(any(target_os = "android", target_os = "ios")))]
async fn servis_kimligi() -> Option<String> {
    use crate::ipc::Data;
    let mut c = crate::ipc::connect(1000, "").await.ok()?;
    c.send(&Data::Config(("id".to_owned(), None))).await.ok()?;
    match c.next_timeout(1000).await {
        Ok(Some(Data::Config((ad, Some(v))))) if ad == "id" && !v.is_empty() => Some(v),
        _ => None,
    }
}

/// Bu cihazdan başka bir cihaza bağlanılabilir mi? (bağlanan taraf)
pub async fn giden_izinli_async() -> Result<Lisans, String> {
    #[cfg(not(any(target_os = "android", target_os = "ios")))]
    let (jeton, id): (String, String) = {
        let jeton = crate::ipc::get_option_async(SECENEK).await;
        let id = match servis_kimligi().await {
            Some(v) => v,
            None => Config::get_id(),
        };
        (jeton, id)
    };
    #[cfg(any(target_os = "android", target_os = "ios"))]
    let (jeton, id): (String, String) = (Config::get_option(SECENEK), Config::get_id());

    let l = coz(&jeton, &id)?;
    if l.tur != "teknisyen" {
        return Err(
            "Bu cihazın lisansı yalnızca destek almak içindir. Başka bir cihaza bağlanmak için teknisyen lisansı gerekir."
                .to_owned(),
        );
    }
    Ok(l)
}
