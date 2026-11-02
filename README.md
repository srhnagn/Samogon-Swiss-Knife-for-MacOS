# Samogon — Swiss Knife for MacOS

<p align="center">
  <strong>Air-Gapped · Zero-Trust · Native macOS Notch, Display & Power Utility</strong><br>
  Tek bir menü çubuğu ve dinamik çentik altında düzinelerce macOS aracının gücü.
</p>

<p align="center">
  <a href="https://github.com/srhnagn/Samogon-Swiss-Knife-for-MacOS"><img src="https://img.shields.io/badge/Status-Air--Gapped%20Zero--Trust-000000?style=for-the-badge&logo=apple&logoColor=32EB8C" alt="Air-Gapped Zero-Trust"></a>
  <a href="https://github.com/srhnagn/Samogon-Swiss-Knife-for-MacOS"><img src="https://img.shields.io/badge/Platform-macOS%2014%2B%20Apple%20Silicon-black?style=for-the-badge" alt="macOS 14+ Apple Silicon"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0--or--later-blue?style=for-the-badge" alt="License GPL 3.0 or later"></a>
</p>

---

## 🛡️ Air-Gapped & Zero-Trust Güvenlik Mimarisi

Samogon, en yüksek gizlilik ve güvenlik standartlarına göre tasarlanmış, ağ erişiminden tamamen arındırılmış (**Air-Gapped**) yerel bir macOS aracıdır:

* **0 Ağ Sembolü (Zero Network Symbols):** Uygulama ikilisinde hiçbir `URLSession`, `CFNetwork`, `NSURLConnection`, `socket` veya HTTP bağlantı sembolü bulunmaz (`nm -u` ile doğrulanmıştır).
* **0 Açık Soket (Zero Open Sockets):** Sistem üzerinde hiçbir TCP/UDP dinleyici veya giden soket açmaz (`lsof -i` ile teyitlidir).
* **Fail-Closed Güvenlik:** Telemetri, analitik, harici ping veya gizli arka plan çağrıları tamamen sıfırdır. Verileriniz asla Mac'inizi terk etmez.

---

## ⚡ Temel Yetenekler

### 🖥️ Harici Ekran HiDPI & Çözünürlük Yöneticisi (BetterDisplay Tarzı)
* **Saf HiDPI Ölçekleme:** 4K ve harici monitörlerde fiziksel video sinyalini her zaman yerel 4K (3840×2160) donanım çözünürlüğünde sabit tutar. Asla bulanıklaştırma yapmaz.
* **Retina UI Slider:** macOS Sistem Ayarları ve BetterDisplay mantığıyla metin ve arayüz boyutlarını Retina netliğinde yaklaştırıp uzaklaştırır (`1280×720`, `1920×1080 2x`, `2048×1152`, `2560×1440`, `3840×2160 Native`).
* **High Resolution (HiDPI) Kilidi:** Düşük çözünürlüklü bulanık modları gizleyerek kristal netlikte Retina modlarını zorunlu kılar.
* **DDC/CI Donanımsal Parlaklık:** Harici monitörlerin arka aydınlatmasını klavye tuşlarıyla veya arayüzden doğrudan donanım seviyesinde ayarlar.

### 📸 Akıllı Kaydırmalı Ekran Görüntüsü (Shottr Tarzı)
* **Otomatik Kaydırma (Auto-Scroll):** Web sayfalarını, uzun sohbetleri veya kod dosyalarını Vision motoru (`VNTranslationalImageRegistrationRequest`) ile otomatik olarak kaydırıp piksel kusursuzluğunda birleştirir.
* **Gelişmiş Yakalama:** Alan, pencere, tam ekran veya kaydırmalı ekran görüntüsü tek tıkla veya kısayolla alınır.

### 🖱️ Gelişmiş Fare & Hareket Sistemi (Mac Mouse Fix Alternatifi)
* **Tekerlek Tek Tık:** Hızlı Arama & Önizleme (macOS Native Lookup & Quick Look - Event 33).
* **Tekerlek Çift Tık:** Akıllı Yakınlaştırma (macOS Smart Zoom - Event 32).
* **Tekerlek + Sürükleme:** Spaces ve Mission Control geçişleri.
* **Cmd + Scroll Pürüzsüz Zoom:** GPU hızlandırmalı mikroadım yakınlaştırma.
* **Ters / Bağımsız Kaydırma:** Trackpad ve fare tekerleğinin kaydırma yönlerini birbirinden bağımsız yönetir.

### 🏝️ Dinamik Çentik (Notch Shelf) & Pano
* **Dinamik Çentik:** MacBook kamerasının etrafındaki veya harici ekrandaki simüle çentik üzerinde medya kontrolleri, ses seviyesi ve HUD göstergeleri.
* **Sürükle-Bırak Rafı (Shelf):** Dosya, metin ve bağlantıları imleç yanında geçici olarak park etme ve taşıma.
* **Pano Geçmişi (Clipboard Manager):** Kopyalanan tüm metin ve görselleri yerel SQLite veritabanında saklar, hızlı arama ve yapıştırma sunar (Maccy alternatifi).

### 🛠️ Sistem Araçları
* **Uyanık Kalma (Keep Awake / Amphetamine):** Zamanlayıcı veya kapak kapalıyken Mac'in uyumasını engeller.
* **Pencere Düzenleyici (Window Snapping):** Pencereleri ekran kenarlarına veya köşelerine anında yerleştirir.
* **Klavye Temizleme Modu:** Tuş basışlarını geçici olarak kilitler.
* **Uygulama Kaldırıcı (AppCleaner):** Uygulamaları tüm artık dosyaları, önbellekleri ve tercihleriyle temizler.

---

## 🚀 Kurulum ve Derleme

Samogon, harici paket bağımlılığı veya üçüncü parti pod gerektirmeden saf Swift ve Apple yerel kütüphaneleri (AppKit, SwiftUI, Vision, IOKit) ile derlenir:

```sh
# Depoyu klonlayın
git clone https://github.com/srhnagn/Samogon-Swiss-Knife-for-MacOS.git
cd "Samogon-Swiss-Knife-for-MacOS"

# Derleyin ve /Applications dizinine kurup çalıştırın
./build.sh --install
```

### Sistem Gereksinimleri
* Apple Silicon (M1 / M2 / M3 / M4 serisi Mac)
* macOS 14 Sonoma veya daha yenisi
* Xcode Command Line Tools (`xcode-select --install`)

---

## 🔒 Gizlilik ve Güvenlik Bildirgesi

1. **Hiçbir Veri Dışarı Çıkmaz:** Samogon tamamen yerel çalışan (local-only) ve hava boşluklu (air-gapped) bir araçtır.
2. **Sıfır İzleyici / Sıfır Reklam:** Hiçbir kullanıcı davranışı kaydedilmez veya analiz edilmez.
3. **Şeffaf İzinler:** Erişilebilirlik ve Ekran Kaydı izinleri yalnızca pencere yönetimi ve ekran görüntüsü motoru için kullanılır.

---

## 📜 Lisans

Bu proje [GPL-3.0-or-later](LICENSE) lisansı altındadır.
Telif Hakkı (C) 2026 Samogon.
