# Naskah video demo (sekitar 4 menit 30 detik)

Rekam layar dan suara sendiri (misalnya OBS, Xbox Game Bar `Win+Alt+R`, atau Loom). Bacakan bagian **Ucapkan** dengan santai, lalu lakukan langkah di bagian **Lakukan** sambil berbicara.

Siapkan dulu, masing-masing di tab sendiri:
1. `docs/architecture.png`
2. Website Eventory, dalam keadaan belum login
3. AWS Console di region Sydney: CloudFormation, API Gateway, Lambda, DynamoDB, Cognito, CloudWatch Dashboard, Alarm, EventBridge Scheduler, Budgets
4. `docs/evidence/failure-recovery-output.txt`

Akun demo ada di file `demo-login.txt` yang dibuat saat seeding. Jangan tampilkan password di layar.

---

## 1. Pembuka dan arsitektur (0:00 sampai 0:40)

**Lakukan:** tampilkan diagram arsitektur.

**Ucapkan:**
"Halo, saya Marcelinus Dinoglide Yoga Prakoso, NIU 533842. Ini demo proyek akhir saya, Eventory, platform agenda dan tiket acara kampus. Saya memakai Track C Serverless. Website disimpan di S3 dan disajikan lewat CloudFront. Login memakai Amazon Cognito. Semua data lewat API Gateway, diproses Lambda, lalu disimpan di DynamoDB. Poster acara di-upload langsung ke S3. Untuk monitoring saya pakai CloudWatch, X-Ray, dan SNS. Saya juga menambahkan EventBridge Scheduler untuk pengingat harian dengan SQS sebagai dead-letter queue. Semuanya dibuat dari satu template AWS SAM."

## 2. Website sebagai tamu dan peserta (0:40 sampai 1:30)

**Lakukan:** tunjukkan katalog, klik filter kategori, lalu login sebagai `demo-peserta@eventory.test`. Tunjukkan bahwa menu penyelenggara tidak muncul.

**Ucapkan:**
"Tanpa login, tamu bisa melihat katalog acara yang sudah terbit. Data ini diambil dari route GET publik di API Gateway. Sekarang saya masuk sebagai peserta. Login dikirim langsung ke Cognito, dan Cognito mengembalikan ID token JWT. Peserta bisa melihat acara, tetapi tidak bisa membuat atau mengubah acara, karena peserta tidak ada di grup penyelenggara."

## 3. Penyelenggara membuat acara (1:30 sampai 2:30)

**Lakukan:** logout, lalu login sebagai `demo-hmti@eventory.test`. Buat acara baru dan pilih poster. Simpan sebagai draf, lalu terbitkan dan kembali ke katalog.

**Ucapkan:**
"Sekarang saya login sebagai penyelenggara HMTI. Akun ini ada di grup Cognito penyelenggara. Saya buat acara baru dan memilih poster. Poster tidak lewat Lambda: Lambda hanya membuat presigned URL, lalu browser meng-upload langsung ke bucket S3 yang tetap privat. Acara tersimpan sebagai draf, jadi belum terlihat publik. Setelah saya terbitkan, acaranya muncul di katalog."

## 4. Tur AWS Console (2:30 sampai 3:40)

**Lakukan:** buka setiap halaman console secara berurutan, sekitar 7 sampai 8 detik per halaman.

**Ucapkan:**
"Di CloudFormation, semua resource ada di stack eventory. Di API Gateway, route POST, PUT, dan DELETE memakai authorizer JWT dari Cognito. Token yang tidak valid ditolak sebelum Lambda dipanggil. Ada lima Lambda, dan masing-masing punya IAM role sendiri dengan izin minimum. Di DynamoDB terlihat data acara yang baru saya buat. Di Cognito ada user dan grup penyelenggara. Dashboard CloudWatch menampilkan request, error, dan latency, dan alarm mengirim email lewat SNS saat ada error. EventBridge Scheduler memanggil Lambda pengingat setiap pukul tujuh pagi untuk acara besok."

## 5. Pengujian dan biaya (3:40 sampai 4:30)

**Lakukan:** tampilkan `failure-recovery-output.txt`, lalu halaman Budgets.

**Ucapkan:**
"Ini hasil pengujian otomatis saya: dua belas uji lulus. Data tetap utuh setelah cold start Lambda. Token yang diubah satu karakter ditolak dengan 401, dan penyelenggara lain tidak bisa mengubah acara milik orang lain, hasilnya 403. Saat event-service saya matikan, API gagal tetapi website tetap bisa dibuka, lalu setelah dipulihkan datanya masih utuh. Error Lambda juga memicu alarm. Untuk biaya, saya pasang AWS Budgets dengan batas satu dolar. Di lima puluh sen, Lambda cost-guard otomatis mematikan API dan Lambda. Sampai sekarang biayanya nol dolar."

## 6. Penutup (4:30 sampai 4:45)

**Ucapkan:**
"Trade-off utamanya: saya pakai serverless supaya tidak ada server yang menyala terus dan biaya hampir nol, dengan konsekuensi ada cold start di request pertama. Setelah video ini, semua resource saya hapus dengan script destroy. Terima kasih."

---

Setelah merekam: upload ke YouTube (Unlisted) atau Google Drive (siapa saja yang punya link bisa melihat), lalu jalankan `./scripts/destroy.sh`.
