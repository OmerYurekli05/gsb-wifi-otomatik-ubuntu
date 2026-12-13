# GSB WiFi otomatik giriş (Ubuntu)

KYK/GSB yurtlarındaki **GSBWIFI** ağına otomatik bağlanan, giriş sayfasını kendisi dolduran ve bağlantı koptuğunda yeniden bağlanan küçük bir Linux aracı. Masaüstüne **GSB WiFi Bağlan** ve **GSB WiFi Durdur** simgelerini ekler.

Windows sürümü ayrı bir depoda: [gsb-wifi-otomatik](https://github.com/OmerYurekli05/gsb-wifi-otomatik)

> **Resmi değildir.** Gençlik ve Spor Bakanlığı ya da GSB ile hiçbir ilişkisi yoktur. Yalnızca kendi GSB hesabınla, kendi bilgisayarında kullan. Kullanım sorumluluğu kullanıcıya aittir.

## Nasıl çalışır
**GSB WiFi Bağlan**'a bir kez tıklarsın. Script arka planda çalışmaya başlar ve bilgisayar kapanana ya da **Durdur**'a basana kadar devam eder. 15 saniyede bir iki şeyi kontrol eder:

1. **GSBWIFI'ye bağlı mısın?** Değilsen NetworkManager (`nmcli`) ile bağlanır.
2. **İnternet var mı?** Yoksa (örneğin oturum düştüyse) `wifi.gsb.gov.tr` giriş sayfasına TC ve şifreni gönderip tekrar giriş yapar.

Bağlanınca ya da tekrar giriş yapınca masaüstüne bildirim gelir. İkinci kez başlatmak bir şey yapmaz, aynı anda yalnızca bir kopya çalışır.

### "Maksimum cihaz sayısına ulaştınız" sayfası
GSB aynı anda yalnızca bir cihaza izin verir. Giriş bu sayfaya düşerse script sayfadaki oturum tablosuna bakar:

- **Oturum bu bilgisayarın eski oturumuysa** (aynı MAC adresi, ör. bağlantı koptu ama portal oturumu açık kaldı) sormadan kapatır ve yeniden giriş yapar.
- **Oturum başka bir cihazdaysa** (ör. telefonun) bir pencere açıp sorar: *"O cihazın oturumunu kapatıp bu bilgisayara geçeyim mi?"*
  - **Sonlandır ve geç**: diğer cihazın oturumunu kapatır ve bu bilgisayardan giriş yapar. Diğer cihazın interneti kesilir.
  - **Hayır** ya da 2 dakika cevap verilmezse diğer cihaz bağlı kalır ve 10 dakika boyunca tekrar sorulmaz.

Telefonlar her ağa rastgele bir MAC adresiyle bağlanır. Bu yüzden tabloda gördüğün `c2-…`, `da-…` gibi adresler genelde telefonundur.

> Script başlayınca seni GSBWIFI'ye geçirir. Başka bir ağa (ör. telefon hotspot'u) bağlıysan oradan koparır.

## Gizlilik: hiçbir veri toplanmaz
- **TC kimlik numaran ve şifren yalnızca senin bilgisayarında**, `~/.config/gsb-wifi/credentials` dosyasında durur. Dosyayı yalnızca senin kullanıcın okuyabilir (izin `600`). Dosya şifreli değildir, bilgisayarını başkalarıyla aynı kullanıcı hesabından paylaşıyorsan bunu göz önünde bulundur.
- Script **yalnızca şu adreslere** bağlanır:
  - `wifi.gsb.gov.tr`: GSB'nin kendi giriş sayfası. TC ve şifre yalnızca buraya, HTTPS ile ve **sertifika doğrulamasıyla** gönderilir. Biri "GSBWIFI" adında sahte bir ağ kurup seni başka bir siteye yönlendirirse sertifika tutmaz ve bilgiler gönderilmez.
  - `connectivitycheck.gstatic.com/generate_204`: Android ve Ubuntu'nun da kullandığı "internet var mı?" testi. Kişisel bilgi gönderilmez.
- TC ve şifre `curl`'e komut satırından değil stdin üzerinden verilir, bu yüzden `ps` gibi araçlarda görünmez.
- Günlük dosyasına (`$XDG_RUNTIME_DIR/gsb-wifi.log`) TC ya da şifre **yazılmaz**. Bu dosya bilgisayar kapanınca silinir.
- Telemetri, analitik ya da otomatik güncelleme **yok**. Kod düz Bash'tir, her satırını okuyabilirsin.

## Kurulum
Gereksinimler: Ubuntu (ya da NetworkManager kullanan başka bir dağıtım), `nmcli`, `curl`, `notify-send`, `python3`, `zenity`. Ubuntu'da hepsi hazır gelir.

```bash
git clone https://github.com/OmerYurekli05/gsb-wifi-otomatik-ubuntu.git
cd gsb-wifi-otomatik-ubuntu
./install.sh
```

Kurulum senden GSB kullanıcı adını (TC kimlik no) ve şifreni ister. Şifreyi yazarken ekranda hiçbir şey görünmez, bu normaldir.

Sonra masaüstündeki **GSB WiFi Bağlan**'a çift tıkla. İlk tıklamada "güvenilmeyen uygulama" uyarısı çıkarsa simgeye sağ tıklayıp **Başlatmaya İzin Ver**'i seç.

GSBWIFI ağına en az bir kez elle bağlanmış olman gerekir, böylece NetworkManager'da kayıtlı olur.

| Komut | Ne yapar |
|---|---|
| `./install.sh` | Scripti `~/.local/bin`'e kurar, masaüstüne ve uygulama menüsüne simgeleri ekler. |
| `./install.sh --kimlik-degistir` | TC/şifreyi yeniden sorar. |
| `./install.sh --kaldir` | Her şeyi kaldırır, TC/şifre dosyasını da siler. |
| `gsb-wifi.sh stop` | Çalışan scripti durdurur (masaüstündeki **Durdur** simgesiyle aynı). |

## Sorun giderme
Bağlanmazsa günlüğe bak:

```bash
cat $XDG_RUNTIME_DIR/gsb-wifi.log
```

- **"portal açılamadı ya da sertifikası geçersiz"**: Giriş sayfasına ulaşılamadı. Şifreli DNS (DoH) ya da DNS değiştiren bir araç kullanıyorsan kapatıp tekrar dene, çünkü `wifi.gsb.gov.tr` GSB ağının kendi DNS'inden çözülür.
- **Sürekli "portal girişi deneniyor"**: TC ya da şifre yanlış olabilir. `./install.sh --kimlik-degistir` ile düzelt. Portal çok sayıda hatalı denemeyi engelleyebilir, bu yüzden scripti uzun süre yanlış şifreyle çalışır bırakma.
- **"sonlandırılacak oturum bulunamadı"**: Portal sayfasının yapısı değişmiş olabilir. Sayfa `$XDG_RUNTIME_DIR/gsb-wifi-maxcihaz.html` dosyasına kaydedilir. İçinde TC ya da şifre yoktur, sadece oturum tablosu (başlangıç saati ve MAC adresleri) vardır.
- Kontrol sıklığını değiştirmek için `gsb-wifi.sh` içindeki `INTERVAL=15` değerini düzenleyip `./install.sh`'i tekrar çalıştır.

## Lisans
MIT
