# Güvenlik modeli

KeyOnly SSH; yanlışlıkla erişim kaybı, güvensiz ağda host taklidi, tehlikeli yapılandırma önceliği, dotenv komut enjeksiyonu ve geniş kapsamlı yedek silmeye karşı koruma sağlar. Ele geçirilmiş istemciyi, root erişimi kaybedilmiş sunucuyu, kilidi açık çalınmış özel anahtarı, kötü niyetli SSH uygulamasını veya tüm kurtarma kanallarının kaybını çözmez.

SSH ve SCP, yalıtılmış `known_hosts` dosyasındaki doğrulanmış ED25519 sunucu anahtarını kullanır. İstemci bağlantı paylaşımını ve diğer sunucu anahtarı güven kaynaklarını kapatır. Açık anahtarlar, sahipliği denetlenen geçici tek kayıtlı dosyalarda yüklenir. Kurucu, zaten yetkilendirilmiş anahtarın seçeneklerini korur. Parola ve parola cümlesi istemlerini OpenSSH ile sudo yönetir.

Hedef denetimi Ubuntu veya Rocky, systemd, geçerli sözdizimi ve erken include düzeni gerektirir. `Match` bloğu içeren yapılandırma elle incelenmelidir. Ayrıcalıklı betikler temiz ortamla başlatılan root kabuğunda doğrudan çalışır. `apply`, sshd yapılandırmasını gerçek yolu doğrulanmış, kip 700 bir `/root` altına yedekler ve yönetilen dosyayı kurmadan önce systemd zamanlayıcısını başlatır. Canlı doğrulama başarısız olursa önceki ayar geri yüklenir. İstemci erişimi kesilirse geri almayı zamanlayıcı dener.

Değişiklik sonrası başarı, yeni anahtar süreci ve açık anahtarı kapalı istemcide yalnız `publickey` yönteminin sunulduğu kanıtını ister. Raporlar parmak izi ve operasyonel metadata içerir; anahtar, kimlik bilgisi, ortam metni, rastgele config veya ayrıntılı SSH izi içermez.

Yedekler SSH politikasını, direktiflerdeki kullanıcıları ve ağ düzenini gösterebilir; hassas root verisi sayın. Silme; geçerli kimlik, manifest/özet, gerçek yol sınırı, sembolik bağ bulunmaması, tamamlanmış doğrulama/rapor ve açık onay ister. Kabul bitene kadar `keep` kullanın, sonra politikaya göre silin. Bant dışı konsol ve istemci özel anahtarının şifreli çevrimdışı kopyasını koruyun.
