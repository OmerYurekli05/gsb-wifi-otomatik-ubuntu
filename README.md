# Oto WiFi Giriş (Ubuntu)

Yurt (**GSBWIFI**) ve okul (**CU-WiFi**, Çukurova Üniversitesi) ağlarına otomatik bağlanan, giriş sayfasını kendisi dolduran ve bağlantı koptuğunda yeniden bağlanan küçük bir Linux aracı. Masaüstüne **Oto WiFi Bağlan** ve **Oto WiFi Durdur** simgelerini ekler.

Yurt için Windows sürümü ayrı bir depoda: [gsb-wifi-otomatik](https://github.com/OmerYurekli05/gsb-wifi-otomatik)

> **Resmi değildir.** Gençlik ve Spor Bakanlığı, GSB ya da Çukurova Üniversitesi ile hiçbir ilişkisi yoktur. Yalnızca kendi hesabınla, kendi bilgisayarında kullan. Kullanım sorumluluğu kullanıcıya aittir.

## Nasıl çalışır
**Oto WiFi Bağlan**'a bir kez tıklarsın. Script arka planda çalışmaya başlar ve bilgisayar kapanana ya da **Durdur**'a basana kadar devam eder. 15 saniyede bir şunlara bakar:

1. **Hangi ağdasın?**
   - GSBWIFI'deysen yurttasın, GSB portalını kullanır.
   - CU-WiFi'deysen okuldasın, okulun Sophos portalını kullanır.
   - Başka bir ağdaysan (ev, telefon hotspot'u) **hiçbir şeye dokunmaz.**
   - Hiçbir ağa bağlı değilsen etrafta görünen bilinen ağa bağlanır.
2. **İnternet var mı?** Yoksa o ağın giriş sayfasına kullanıcı adını ve şifreni gönderip giriş yapar.
3. **Okuldaysan gerekirse oturumu canlı tutar.** Sophos portalı, açık sayfa üzerinden 3 dakikada bir "hâlâ buradayım" isteği isteyecek şekilde ayarlanabilir. Script bu isteği kendisi gönderir, böylece sayfayı açık tutman gerekmez. Portal bu özelliğin kapalı olduğunu söylerse (`live_off`, Çukurova'da şu an böyle) script istek göndermeyi bırakır.

Bağlanınca ya da tekrar giriş yapınca masaüstüne bildirim gelir. Aynı anda yalnızca bir kopya çalışır.

### Yurtta "Maksimum cihaz sayısına ulaştınız" sayfası
GSB aynı anda yalnızca bir cihaza izin verir. Giriş bu sayfaya düşerse script sayfadaki oturum tablosuna bakar:

- **Oturum bu bilgisayarın eski oturumuysa** (aynı MAC adresi, ör. bağlantı koptu ama portal oturumu açık kaldı) sormadan kapatır ve yeniden giriş yapar.
- **Oturum başka bir cihazdaysa** (ör. telefonun) bir pencere açıp sorar: *"O cihazın oturumunu kapatıp bu bilgisayara geçeyim mi?"*
  - **Sonlandır ve geç**: diğer cihazın oturumunu kapatır ve bu bilgisayardan giriş yapar. Diğer cihazın interneti kesilir.
  - **Hayır** ya da 2 dakika cevap verilmezse diğer cihaz bağlı kalır ve 10 dakika boyunca tekrar sorulmaz.

Telefonlar her ağa rastgele bir MAC adresiyle bağlanır. Bu yüzden tabloda gördüğün `c2-…`, `da-…` gibi adresler genelde telefonundur.

## Gizlilik: hiçbir veri toplanmaz
- **Kullanıcı adların ve şifrelerin yalnızca senin bilgisayarında**, `~/.config/oto-wifi/` klasöründe durur (`gsb` ve `cu` dosyaları). Bu dosyaları yalnızca senin kullanıcın okuyabilir (izin `600`). Dosyalar şifreli değildir, bilgisayarını başkalarıyla aynı kullanıcı hesabından paylaşıyorsan bunu göz önünde bulundur.
- Script **yalnızca şu adreslere** bağlanır:
  - `wifi.gsb.gov.tr`: GSB'nin giriş sayfası. TC ve şifre yalnızca buraya gönderilir.
  - `netlogin.cu.edu.tr:8090`: okulun giriş sayfası. CU kullanıcı adı ve şifresi yalnızca buraya gönderilir.
  - `connectivitycheck.gstatic.com/generate_204`: Android ve Ubuntu'nun da kullandığı "internet var mı?" testi. Kişisel bilgi gönderilmez.
- **Sahte ağa karşı koruma:** Şifreler yalnızca HTTPS ile ve **sertifika doğrulamasıyla** gönderilir. Biri "GSBWIFI" ya da "CU-WiFi" adında sahte bir ağ kurup seni başka bir siteye yönlendirirse sertifika tutmaz ve bilgiler gönderilmez. Her ağın şifresi yalnızca kendi portalına gider.
- Şifreler `curl`'e komut satırından değil stdin üzerinden verilir, bu yüzden `ps` gibi araçlarda görünmez.
- Günlük dosyasına (`$XDG_RUNTIME_DIR/oto-wifi.log`) şifre ve kullanıcı adı **yazılmaz**. Bu dosya bilgisayar kapanınca silinir.
- Telemetri, analitik ya da otomatik güncelleme **yok**. Kod düz Bash'tir, her satırını okuyabilirsin.

## Kurulum
Gereksinimler: Ubuntu (ya da NetworkManager kullanan başka bir dağıtım), `nmcli`, `curl`, `notify-send`, `python3`, `zenity`. Ubuntu'da hepsi hazır gelir.

```bash
git clone https://github.com/OmerYurekli05/oto-wifi-giris.git
cd oto-wifi-giris
./install.sh
```

Kurulum hangi ağlar için otomatik giriş istediğini sorar (yurt, okul ya da ikisi), sonra kullanıcı adını ve şifreni ister. Şifreyi yazarken ekranda hiçbir şey görünmez, bu normaldir.

Sonra masaüstündeki **Oto WiFi Bağlan**'a çift tıkla. İlk tıklamada "güvenilmeyen uygulama" uyarısı çıkarsa simgeye sağ tıklayıp **Başlatmaya İzin Ver**'i seç.

Ağlara en az bir kez elle bağlanmış olman gerekir, böylece NetworkManager'da kayıtlı olurlar.

| Komut | Ne yapar |
|---|---|
| `./install.sh` | Scripti `~/.local/bin`'e kurar, eksik giriş bilgilerini sorar, masaüstüne ve uygulama menüsüne simgeleri ekler. Eski `gsb-wifi` kurulumunu bulursa kaldırır ve bilgilerini taşır. |
| `./install.sh --kimlik-degistir gsb` | Yurt (GSB) bilgilerini yeniden sorar. |
| `./install.sh --kimlik-degistir cu` | Okul (CU) bilgilerini yeniden sorar. |
| `./install.sh --kaldir` | Her şeyi kaldırır, giriş bilgilerini de siler. |
| `oto-wifi.sh stop` | Çalışan scripti durdurur (masaüstündeki **Durdur** simgesiyle aynı). |

## Başka bir ağ eklemek
`oto-wifi.sh` başındaki `PROFILE` listesine ağın adını ve bir profil adı ekleyip `<profil>_login` fonksiyonunu yazman yeterli. Okulun Sophos (Cyberoam) portalı birçok üniversitede ve kurumda kullanılır. Başka bir Sophos portalı için `CU_PORTAL` adresini değiştirmek çoğu zaman yeterlidir.

## Sorun giderme
Bağlanmazsa günlüğe bak:

```bash
cat $XDG_RUNTIME_DIR/oto-wifi.log
```

- **"portal açılamadı ya da sertifikası geçersiz"**: Giriş sayfasına ulaşılamadı. Şifreli DNS (DoH) ya da DNS değiştiren bir araç kullanıyorsan kapatıp tekrar dene. `wifi.gsb.gov.tr` ve `netlogin.cu.edu.tr` ağın kendi DNS'inden çözülür.
- **"giriş reddedildi"**: Kullanıcı adı ya da şifre yanlış olabilir. `./install.sh --kimlik-degistir gsb` (ya da `cu`) ile düzelt. Portallar çok sayıda hatalı denemeyi engelleyebilir, bu yüzden scripti uzun süre yanlış şifreyle çalışır bırakma.
- **"sonlandırılacak oturum bulunamadı"**: GSB'nin maksimum cihaz sayfasının yapısı değişmiş olabilir. Sayfa `$XDG_RUNTIME_DIR/oto-wifi-maxcihaz.html` dosyasına kaydedilir. İçinde şifre yoktur, sadece oturum tablosu (başlangıç saati ve MAC adresleri) vardır.
- **Okul WiFi'si yavaşsa**: Ubuntu'da WiFi güç tasarrufu bazı Intel kartlarda yüksek gecikmeye yol açar. Kapatmak için:
  ```bash
  sudo sed -i 's/wifi.powersave = 3/wifi.powersave = 2/' /etc/NetworkManager/conf.d/default-wifi-powersave-on.conf
  ```
- Kontrol sıklığını değiştirmek için `oto-wifi.sh` içindeki `INTERVAL=15` değerini düzenleyip `./install.sh`'i tekrar çalıştır.

## Lisans
MIT
