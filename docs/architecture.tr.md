# Mimari

PowerShell ve Bash istemcileri aynı yapılandırma sözleşmesini ve Linux betiklerini paylaşır. İstemciler ED25519 sunucu anahtarını sabitler, OpenSSH yapılandırmasını yalıtır ve bağlantı paylaşımını kapatır. Ayrıcalıklı betikler doğrudan sudo ile temiz bir ortamda başlatılan kabuğa iletilir. İstemci raporları temizler ve yedek saklama işlemini başarı sonrasına bırakır.

Uzak denetim işletim sistemini, servisi, çalıştırılabilir dosyayı, include düzenini, sözdizimini ve etkin kimlik doğrulamayı denetler. sshd bir `Match` bloğu ayrıştırırsa elle inceleme gerekir. Anahtar kurucu, zaten yetkilendirilmiş anahtarın seçeneklerini korur. `apply` ana dosyayı ve drop-in dosyalarını manifestle yedekler, geri alma zamanlayıcısını başlatır, yönetilen dosyayı atomik kurar, sözdizimini ve etkin değerleri sınar, ardından SSH servisini yeniden yükler. Root sahipliğindeki kilit, hazırlanan değişikliklerle geri alma işlemlerini sıraya alır.

Servis yeniden yüklendikten sonra istemci yeni bir anahtar oturumu açar ve sunucunun yalnızca `publickey` sunduğunu doğrular. Testler geçince değişiklik kalıcı yapılır ve zamanlayıcı durdurulur. Testler başarısız olursa istemci geri alma ister. Erişim kesilirse geri almayı zamanlayıcı dener. Raporlama ve isteğe bağlı yedek temizliği onaydan sonra yapılır.

Test katmanları: bağımlılıksız parser/transport/workflow birimleri, uzak hata enjeksiyonu ve yıkıcı işlem korumaları, CLI/doküman paritesi, depo hijyeni ve gerçek sshd kullanan geçici Ubuntu/Rocky entegrasyonu.
