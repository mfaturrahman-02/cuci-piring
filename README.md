# CuciPiring 🍽️🫧

> **Catatan Pembuatan:** Seluruh isi proyek ini — mulai dari **aset visual (gambar, latar, ikon, sprite)**, **aset audio (BGM & SFX)**, hingga **seluruh kode GDScript dan konfigurasi proyek** — dibuat sepenuhnya menggunakan **AI**.

Game kasual 2D mencuci piring bergaya *clip art* yang santai, ringan, dan bisa dimainkan langsung di browser. Dibangun menggunakan **Godot Engine 4.7.2** dengan **GDScript** standar dan renderer **GL Compatibility**.

## Mainkan Langsung
Setelah GitHub Pages diaktifkan, game dapat diakses di:
**https://mfaturrahman-02.github.io/cuci-piring/**

## Fitur Utama
- **Layar Menu Awal Interaktif (`menu.tscn`)**
  - Latar dapur bergaya *clip art*, logo `Cuci Piring` mengapung lembut, gelembung sabun ambien, BGM looping, serta tombol **MULAI** dan **KELUAR** dengan efek *hover/press bounce*.
- **Gameplay Cuci Piring (`main.tscn`)**
  - **4 tahap visual piring:** kotor → mulai berbusa → bilas air → bersih mengilap (`Cling!`).
  - **Kursor spons hidup (`SpongeCursor`):** mengikuti pointer secara halus dengan animasi tekan & ayun saat menggosok (otomatis kembali menjadi kursor panah saat berada di luar layar atau di atas tombol HUD).
  - **Botol `SABUN` interaktif:** klik untuk menyemprotkan busa ekstra dan memberi bonus `+1` progres gosok (*cooldown* `1.5` detik).
  - **3 tumpukan piring kotor berantakan (14 piring):** berkurang bergiliran dari sisi kiri dan kanan bawah, bergoyang saat diambil, dan terisi ulang otomatis saat habis.
  - **Rak pengering 6 slot (`DishRack`):** piring bersih terbang melengkung (*parabolic arc*) ke slot kawat rak pengering. Saat rak penuh (6 piring), rak otomatis dikosongkan pada piring berikutnya sementara total skor terus bertambah.
  - **Efek animasi & partikel prosedural (`CPUParticles2D`):** *idle float*, *squash & stretch + wiggle*, *punch* skor, teks melayang (`+1 Bersih!`, `Busa +1!`, `Rak penuh! Kosongkan!`), tween halus `DirtBar`, gelembung ambien, percikan air, dan bintang kilau — semuanya ringan di renderer **Compatibility**.
- **Sistem Audio & Kontrol HUD**
  - 1 BGM looping (`bgm_cuci_piring.mp3`) dan 4 SFX pendek hasil pemotongan bersih (`sfx_scrub.mp3`, `sfx_rinse.mp3`, `sfx_clean.mp3`, `sfx_new_plate.mp3`) dengan variasi *pitch* acak agar klik berulang tidak monoton.
  - Tombol **`MENU`**, **`BGM: ON/OFF`**, dan **`SFX: ON/OFF`** terpisah di pojok kanan atas.

## Teknologi & Konfigurasi
- **Engine:** Godot Engine `4.7.2-stable`
- **Bahasa:** GDScript 4.x (*static typed*, tanpa C#/.NET)
- **Renderer:** `gl_compatibility` (ringan untuk GPU terintegrasi dan browser)
- **Resolusi desain:** `1280×720` (`canvas_items`, aspect `keep`)
- **Export Web:** Non-threaded (`variant/thread_support = false`) agar dapat langsung berjalan di GitHub Pages tanpa header COOP/COEP khusus.

## Struktur Folder
```text
cuci-piring/
├── .github/workflows/deploy-pages.yml  # Workflow otomatis deploy ke GitHub Pages
├── assets/                             # Aset gambar PNG/JPG & audio MP3 hasil potongan
│   └── audio/
├── build/web/                          # Hasil export Web Godot (index.html, .wasm, .pck, dll.)
├── export_presets.cfg                  # Preset export Web (Thread Support OFF)
├── menu.tscn / menu.gd                 # Scene & logika layar menu utama
├── main.tscn / main.gd                 # Scene & logika gameplay cuci piring
├── project.godot                       # Konfigurasi proyek Godot 4.7.2
└── README.md
```

*(Folder `.godot/` dan `raw_audio/` dikecualikan melalui `.gitignore`.)*

## Cara Menjalankan secara Lokal
1. Pasang **Godot Engine 4.7.x**.
2. Buka Godot → **Import** → pilih file `project.godot` di folder repositori ini.
3. Tekan **F5** (Play Project) untuk mulai dari layar menu awal (`menu.tscn`).

## Cara Export Web & Deploy ke GitHub Pages
1. Di Godot, pasang template export Web lewat **Editor → Manage Export Templates... →** centang **Web → Install**.
2. Buka **Project → Export... →** pilih preset **`Web`** (sudah diset ke `build/web/index.html` dengan **Thread Support** mati) → klik **Export Project... → Save**.
3. Commit dan push proyek (termasuk folder `build/web/`) ke branch `main`.
4. Di GitHub repositori ini, buka **Settings → Pages → Source: GitHub Actions**. Workflow `.github/workflows/deploy-pages.yml` akan otomatis mempublikasikan isi `build/web/` ke GitHub Pages.
