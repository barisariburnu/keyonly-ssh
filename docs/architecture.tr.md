# Mimari

PowerShell ve Bash CLI'ları tek katı yapılandırma sözleşmesini ve aynı uzak Linux betiklerini paylaşır. Yerel ayrıştırıcılar güvensiz dotenv verisini reddeder. Taşıma adaptörleri ED25519 host anahtarını sabitler, ayrı `known_hosts` ile argüman dizileri kurar. İş akışı adaptörleri rastgele adlı betikleri yükler, yerel sudo/parola cümlesi istemlerini korur, güvenlik kapılarını sıralar, raporu temizler ve saklama işlemini başarı sonrasına bırakır.

Uzak audit; Ubuntu/Rocky, servis, binary, include düzeni, sözdizimi ve etkin auth keşfeder. Kullanıcı seviyesindeki kurucu yalnız o kullanıcının `authorized_keys` dosyasını günceller. Yetkili apply, ana config ve normal drop-in dosyalarını manifestli yedekler, yönetilen drop-in'i atomik kurar, sözdizimi/etkin değerleri sınar, reload yapar ve hatada önceki yönetilen dosyayı geri getirir. Verify salt okunurdur. Rollback atomik geri yüklemeden önce kimlik, özet, yol ve sembolik bağları doğrular. Yedek yönetimi açık silmeden önce tüm adayları doğrular.

Harden yaşam döngüsü: host sabitleme → anahtar preflight → gerekirse anahtar bootstrap → audit → preflight → yedek/apply → yeni anahtar süreci → açık anahtarı kapalı parola testi → sunucu verify → yerel rapor → isteğe bağlı onaylı saklama. Her başarısız okta durulur; silmeye geçilmez. Yeni hedef/istemci adaptörleri şema, çıkış kodu, yönetilen dosya sahipliği ve testleri korumalıdır.

Test katmanları: bağımlılıksız parser/transport/workflow birimleri, uzak hata enjeksiyonu ve yıkıcı işlem korumaları, CLI/doküman paritesi, depo hijyeni ve gerçek sshd kullanan geçici Ubuntu/Rocky entegrasyonu.
