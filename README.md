# player-website
Static video player website

## Deploy ke semua domain

`player-website.pages.dev` ter-deploy otomatis lewat integrasi Git.
Domain `*.pages.dev` lainnya (vidring, vidpulse, dst.) memakai Direct Upload,
jadi **tidak** ikut ter-update otomatis saat push.

Setelah mengubah `index.html` atau `assets/`, jalankan:

```powershell
.\deploy-all.cmd
```

Perintah itu akan deploy ke 10 domain lalu memverifikasi bahwa isi tiap domain
identik dengan file lokal (HTTP 200 + hash cocok).

Cek saja tanpa deploy:

```powershell
.\deploy-all.cmd -SkipDeploy
```
