// AyfaDestek lisans kapısı (Ayfa Bilgisayar)
//
// Uygulamanın ana ekranını sarar: geçerli bir lisans yoksa önce lisans etkinleştirme
// ekranını gösterir. Lisans jetonunu "ayfa-lisans" seçeneğine yazar; asıl güvenlik
// denetimi Rust tarafında (src/ayfa_lisans.rs) yapılır, bu ekran kullanıcı deneyimi içindir.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:http/http.dart' as http;
import 'package:window_manager/window_manager.dart';

// yama.py bu değerleri ayfa.json'dan doldurur.
const String kAyfaLisansApi = '__AYFA_LISANS_API__';
const String kAyfaDestekSitesi = '__AYFA_DESTEK_SITESI__';
const String kAyfaFirmaBilgisi = '__AYFA_FIRMA_BILGISI__';
const String _kSecenek = 'ayfa-lisans';
const Color _kAna = Color(0xFF0B5FFF);

class AyfaLisansBilgisi {
  final String kod;
  final String tur;
  final String cihaz;
  final String ad;
  final int bitis;
  AyfaLisansBilgisi(this.kod, this.tur, this.cihaz, this.ad, this.bitis);

  bool get teknisyen => tur == 'teknisyen';
  String get turAdi => teknisyen ? 'Teknisyen' : 'Müşteri';

  /// İmza doğrulaması Rust tarafında yapılır; burada yalnızca içerik okunur.
  static AyfaLisansBilgisi? oku(String jeton) {
    try {
      final ham = base64.decode(jeton.trim());
      if (ham.length <= 64) return null;
      final m = jsonDecode(utf8.decode(ham.sublist(64))) as Map<String, dynamic>;
      return AyfaLisansBilgisi(
        (m['lic'] ?? '').toString(),
        (m['tur'] ?? '').toString(),
        (m['cihaz'] ?? '').toString(),
        (m['ad'] ?? '').toString(),
        (m['bitis'] is int) ? m['bitis'] as int : int.tryParse('${m['bitis']}') ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

class AyfaLisansKapisi extends StatefulWidget {
  final Widget child;
  const AyfaLisansKapisi({Key? key, required this.child}) : super(key: key);

  @override
  State<AyfaLisansKapisi> createState() => _AyfaLisansKapisiState();
}

enum _Durum { yukleniyor, gecerli, etkinlestirme }

class _AyfaLisansKapisiState extends State<AyfaLisansKapisi> {
  _Durum _durum = _Durum.yukleniyor;
  String _cihazId = '';
  String _surum = '';
  AyfaLisansBilgisi? _lisans;
  String _hata = '';
  bool _gonderiliyor = false;
  Timer? _zamanlayici;
  final _kodKontrol = TextEditingController();

  int get _simdi => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  @override
  void initState() {
    super.initState();
    _baslat();
  }

  @override
  void dispose() {
    _zamanlayici?.cancel();
    _kodKontrol.dispose();
    super.dispose();
  }

  Future<void> _baslat() async {
    // Uygulama kimliği (ID) ilk açılışta birkaç saniye içinde oluşur.
    for (var i = 0; i < 60 && _cihazId.isEmpty; i++) {
      try {
        _cihazId = (await bind.mainGetMyId()).trim();
      } catch (_) {}
      if (_cihazId.isEmpty) await Future.delayed(const Duration(milliseconds: 500));
    }
    try {
      _surum = await bind.mainGetVersion();
    } catch (_) {}

    final jeton = await bind.mainGetOption(key: _kSecenek);
    final l = AyfaLisansBilgisi.oku(jeton);
    if (l != null && l.cihaz == _cihazId && l.bitis > _simdi) {
      _lisans = l;
      _durumAyarla(_Durum.gecerli);
      unawaited(_yenile(jeton));
    } else if (jeton.isNotEmpty) {
      // Süresi geçmiş olabilir: internet varsa yenilemeyi dene.
      final yenilendi = await _yenile(jeton);
      if (!yenilendi) _durumAyarla(_Durum.etkinlestirme);
    } else {
      _durumAyarla(_Durum.etkinlestirme);
    }
    _zamanlayici = Timer.periodic(const Duration(hours: 12), (_) async {
      final j = await bind.mainGetOption(key: _kSecenek);
      if (j.isNotEmpty) await _yenile(j);
    });
  }

  void _durumAyarla(_Durum d) {
    if (!mounted) return;
    setState(() => _durum = d);
  }

  Future<Map<String, dynamic>?> _istek(String yol, Map<String, dynamic> govde) async {
    final yanit = await http
        .post(Uri.parse('$kAyfaLisansApi/$yol'),
            headers: {'Content-Type': 'application/json'}, body: jsonEncode(govde))
        .timeout(const Duration(seconds: 20));
    try {
      final m = jsonDecode(utf8.decode(yanit.bodyBytes)) as Map<String, dynamic>;
      m['_kod'] = yanit.statusCode;
      return m;
    } catch (_) {
      return {'ok': false, 'mesaj': 'Lisans sunucusundan beklenmeyen yanıt (${yanit.statusCode}).'};
    }
  }

  /// Jetonu sunucuda yeniler. true: geçerli lisans var.
  Future<bool> _yenile(String jeton) async {
    try {
      final m = await _istek('dogrula.php', {'token': jeton, 'cihaz_id': _cihazId, 'surum': _surum});
      if (m == null) return false;
      if (m['ok'] == true && m['token'] is String) {
        await _kaydet(m['token'] as String);
        return true;
      }
      if (m['iptal'] == true) {
        await bind.mainSetOption(key: _kSecenek, value: '');
        _lisans = null;
        _hata = (m['mesaj'] ?? '').toString();
        _durumAyarla(_Durum.etkinlestirme);
      }
      return false;
    } catch (_) {
      // İnternet yok: mevcut jeton süresi bitene kadar geçerli kalır.
      if (_lisans == null) {
        _hata = 'Lisans doğrulaması için internet bağlantısı gerekiyor.';
      }
      return _lisans != null;
    }
  }

  Future<void> _kaydet(String jeton) async {
    await bind.mainSetOption(key: _kSecenek, value: jeton);
    final l = AyfaLisansBilgisi.oku(jeton);
    if (l != null) {
      _lisans = l;
      _hata = '';
      _durumAyarla(_Durum.gecerli);
    }
  }

  Future<void> _etkinlestir() async {
    final kod = _kodKontrol.text.trim();
    if (kod.isEmpty) {
      setState(() => _hata = 'Lütfen lisans kodunu girin.');
      return;
    }
    if (_cihazId.isEmpty) {
      setState(() => _hata = 'Cihaz kimliği henüz oluşmadı. Birkaç saniye sonra tekrar deneyin.');
      _cihazId = (await bind.mainGetMyId()).trim();
      return;
    }
    setState(() {
      _gonderiliyor = true;
      _hata = '';
    });
    try {
      final m = await _istek('etkinlestir.php', {
        'kod': kod,
        'cihaz_id': _cihazId,
        'platform': Platform.operatingSystem,
        'makine_adi': Platform.localHostname,
        'surum': _surum,
      });
      if (m != null && m['ok'] == true && m['token'] is String) {
        await _kaydet(m['token'] as String);
      } else {
        setState(() => _hata = (m?['mesaj'] ?? 'Etkinleştirme başarısız.').toString());
      }
    } on TimeoutException {
      setState(() => _hata = 'Lisans sunucusuna ulaşılamadı. İnternet bağlantınızı kontrol edin.');
    } catch (_) {
      setState(() => _hata = 'Lisans sunucusuna ulaşılamadı. İnternet bağlantınızı kontrol edin.');
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_durum == _Durum.yukleniyor) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_durum == _Durum.etkinlestirme) {
      return _etkinlestirmeEkrani(context);
    }
    if (!(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return widget.child;
    }
    return Stack(children: [
      Positioned.fill(child: widget.child),
      Positioned(left: 8, bottom: 6, child: _lisansRozeti(context)),
    ]);
  }

  Widget _lisansRozeti(BuildContext context) {
    final l = _lisans;
    if (l == null) return const SizedBox.shrink();
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _lisansPenceresi(context),
        child: Opacity(
          opacity: 0.7,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.verified_user, size: 12, color: l.teknisyen ? _kAna : Colors.green),
              const SizedBox(width: 4),
              Text('Lisans: ${l.turAdi}', style: const TextStyle(fontSize: 11)),
            ]),
          ),
        ),
      ),
    );
  }

  void _lisansPenceresi(BuildContext context) {
    final l = _lisans!;
    showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('AyfaDestek Lisansı'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SelectableText('Kod: ${l.kod}'),
          Text('Tür: ${l.turAdi}${l.teknisyen ? '' : ' (yalnızca destek alır)'}'),
          if (l.ad.isNotEmpty) Text('Kayıtlı: ${l.ad}'),
          SelectableText('Cihaz ID: ${l.cihaz}'),
          const SizedBox(height: 8),
          Text(kAyfaFirmaBilgisi, style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ]),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.of(c).pop();
              await bind.mainSetOption(key: _kSecenek, value: '');
              _lisans = null;
              _kodKontrol.clear();
              _durumAyarla(_Durum.etkinlestirme);
            },
            child: const Text('Lisansı değiştir'),
          ),
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Kapat')),
        ],
      ),
    );
  }

  Widget _etkinlestirmeEkrani(BuildContext context) {
    final tema = Theme.of(context);
    final masaustu = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          if (masaustu)
            Row(children: [
              const Expanded(child: DragToMoveArea(child: SizedBox(height: 40))),
              IconButton(
                tooltip: 'Kapat',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => exit(0),
              ),
            ]),
          Expanded(child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Icon(Icons.support_agent, size: 56, color: _kAna),
                const SizedBox(height: 12),
                Text('AyfaDestek', textAlign: TextAlign.center, style: tema.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text('Ayfa Bilgisayar uzak destek programı', textAlign: TextAlign.center, style: tema.textTheme.bodyMedium?.copyWith(color: Colors.grey)),
                const SizedBox(height: 28),
                Text('Programı kullanmak için size verilen lisans kodunu girin.', style: tema.textTheme.bodyMedium),
                const SizedBox(height: 12),
                TextField(
                  controller: _kodKontrol,
                  enabled: !_gonderiliyor,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]'))],
                  decoration: const InputDecoration(
                    labelText: 'Lisans kodu',
                    hintText: 'AYFA-XXXX-XXXX-XXXX',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _etkinlestir(),
                ),
                if (_hata.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_hata, style: const TextStyle(color: Colors.redAccent)),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 46,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: _kAna, foregroundColor: Colors.white),
                    onPressed: _gonderiliyor ? null : _etkinlestir,
                    child: _gonderiliyor
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Etkinleştir'),
                  ),
                ),
                const SizedBox(height: 24),
                if (_cihazId.isNotEmpty)
                  SelectableText('Cihaz ID: $_cihazId', textAlign: TextAlign.center, style: tema.textTheme.bodySmall),
                const SizedBox(height: 6),
                Text(kAyfaFirmaBilgisi, textAlign: TextAlign.center, style: tema.textTheme.bodySmall?.copyWith(color: Colors.grey)),
                Text(kAyfaDestekSitesi, textAlign: TextAlign.center, style: tema.textTheme.bodySmall?.copyWith(color: _kAna)),
              ]),
            ),
          ),
        )),
        ]),
      ),
    );
  }
}
