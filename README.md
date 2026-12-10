# Eventory

Platform tiket acara kampus berbasis web. Penyelenggara (misalnya himpunan atau BEM) membuat acara seperti seminar, workshop, konser, dan lomba sebagai draf, mengunggah poster, lalu menerbitkannya. Peserta melihat katalog acara beserta harga dan sisa kuota, lalu menyimpan acara yang diminati.

Eventory adalah versi sederhana dari **PassGo**, platform tiket acara yang sebelumnya dibuat secara berkelompok di mata kuliah Pengembangan Aplikasi Web. Di proyek individu ini, aplikasinya dibangun ulang dengan layanan serverless AWS.

Proyek individu mata kuliah AWS Cloud Computing, **Track C: Serverless**. Seluruh infrastruktur ditulis sebagai kode di [`template.yaml`](template.yaml) (AWS SAM / CloudFormation) dan di-deploy ke region **ap-southeast-2 (Sydney)** dengan batas biaya **USD 1** yang diputus otomatis.

| Dokumen | Isi |
|---------|-----|
| [`docs/architecture.png`](docs/architecture.png) | Diagram arsitektur akhir (as-built) |
| [`docs/design-brief.pdf`](docs/design-brief.pdf), [`docs/architecture-diagram.pdf`](docs/architecture-diagram.pdf) | Rancangan awal Week 12 (use case, entitas, endpoint) |
| [`docs/evidence/`](docs/evidence/) | Screenshot AWS dan output pengujian |
| [Video demo (YouTube)](https://youtu.be/GcFsKuQtTQ4) | Aplikasi berjalan, walkthrough AWS Console, arsitektur, dan trade-off |

## Arsitektur

![Arsitektur Eventory](docs/architecture.png)

Alur request:

1. Browser membuka website lewat **CloudFront** (HTTPS). File frontend ada di bucket **S3** privat yang hanya bisa dibaca CloudFront (OAC).
2. Daftar dan masuk langsung ke **Amazon Cognito** User Pool. Cognito mengembalikan **ID token (JWT)** yang berisi `sub`, `email`, dan grup `penyelenggara`.
3. Panggilan data ke **API Gateway (HTTP API)**. Route tulis dilindungi **authorizer JWT** yang memverifikasi tanda tangan, issuer, audience, dan masa berlaku token sebelum Lambda dipanggil.
4. **event-service** (Lambda) membaca dan menulis tabel **DynamoDB** `eventory-events`. Peran penyelenggara dan kepemilikan acara dicek lagi di Lambda.
5. **media-service** (Lambda) membuat presigned URL. Browser meng-upload poster langsung ke bucket S3 poster, lalu poster dibaca lewat CloudFront `/photos/*`.
6. Semua Lambda menulis log ke **CloudWatch Logs** dan trace ke **X-Ray**. **CloudWatch Alarm** mengirim email lewat **SNS** saat ada error, dan **CloudWatch Dashboard** `eventory` menampilkan request, error, latency, dan kapasitas DynamoDB.
7. **AWS Budgets** memantau biaya. Di atas USD 0,50, Lambda **cost-guard** otomatis mematikan API dan Lambda supaya biaya tidak pernah melewati USD 1.
8. **EventBridge Scheduler** memanggil Lambda **reminder** setiap pukul 07.00 WIB. Lambda ini mengambil acara terbit yang mulai besok dari DynamoDB lalu mengirim pengingat lewat SNS. Kalau pemanggilan gagal setelah 2 kali coba, event-nya masuk ke **SQS** sebagai dead-letter queue.

### Pemilihan layanan dan trade-off

| Kebutuhan | Dipilih | Alternatif | Alasan |
|-----------|---------|------------|--------|
| Compute | AWS Lambda (Python 3.12) | EC2, ECS Fargate | Tidak ada server yang menyala terus; bayar per request, gratis sampai 1 juta request per bulan. Trade-off: cold start sekitar 300 ms di request pertama. |
| API | API Gateway **HTTP API** | REST API, Lambda Function URL | HTTP API lebih murah dan cepat dari REST API, dan punya authorizer JWT bawaan untuk Cognito. Dibanding Function URL: satu endpoint untuk semua service, throttling per route, dan CORS hanya untuk domain CloudFront. Trade-off: tidak ada WAF dan X-Ray di HTTP API. |
| Database | DynamoDB (provisioned 2 RCU/2 WCU + 2 GSI) | RDS, Aurora Serverless | Akses data selalu lewat kunci (`eventId`, status, penyelenggara), cocok untuk key-value. RDS menyala 24 jam dan di luar budget USD 1. Provisioned 6/6 berada di bawah kuota always-free 25/25; trade-off: lonjakan besar bisa ter-throttle (on-demand lebih elastis tapi berbayar per request). |
| Akun | Amazon Cognito User Pool (Lite) | Login buatan sendiri | Password dan token dikelola AWS, ada perlindungan brute force, dan gratis sampai 10 ribu pengguna aktif. Peran penyelenggara memakai grup Cognito. |
| Penyimpanan poster | S3 + presigned URL | Upload lewat Lambda | File tidak melewati Lambda (batas payload 6 MB), bucket tetap privat. |
| Frontend | S3 + CloudFront | Amplify Hosting | HTTPS, cache di edge, dan cukup file statis tanpa build. |
| Monitoring | CloudWatch Logs, Alarm, Dashboard, X-Ray, SNS | Tool pihak ketiga | Bawaan AWS dan masuk kuota gratis (10 alarm, 3 dashboard, 5 GB log). |
| Penjadwalan | EventBridge Scheduler + SQS DLQ | Cron di EC2 | Tanpa server; 14 juta pemanggilan per bulan gratis, SQS 1 juta request gratis. Event yang gagal tidak hilang. |
| Kontrol biaya | AWS Budgets + Lambda cost-guard | Hanya email budget | Email saja tidak menghentikan biaya; cost-guard memutus aplikasi otomatis. |

### Riwayat: dari sandbox ke arsitektur akhir

Versi Week 12 berjalan di sandbox AWS Academy yang tidak mengizinkan API Gateway, DynamoDB, Cognito, X-Ray, dan pembuatan IAM role (dicek langsung: `AccessDeniedException`). Saat itu dipakai Lambda Function URL, file JSON di S3, dan `auth-service` buatan sendiri dengan `LabRole`. Untuk versi akhir, aplikasi dipindah ke akun AWS pribadi sehingga rancangan awal bisa dipakai:

| Week 12 (sandbox) | Versi akhir | Yang berubah |
|-------------------|-------------|--------------|
| Lambda Function URL, satu per service | API Gateway HTTP API | Satu endpoint, authorizer JWT, throttling, CORS terbatas |
| File JSON per acara di S3 (`If-Match`) | DynamoDB + GSI `byStatus`, `byOrganizer` | Query katalog tanpa membaca semua objek; optimistic lock dengan `ConditionExpression` |
| `auth-service` (PBKDF2 + token HMAC) | Cognito User Pool + grup `penyelenggara` | Tidak ada lagi kode kriptografi buatan sendiri |
| `LabRole` untuk semua Lambda | 1 IAM role per Lambda (least privilege) | event-service hanya ke tabel acara, media-service hanya `PutObject` ke `photos/` |
| CloudWatch Logs + Alarm | + Dashboard, X-Ray, alarm 5xx API, Budgets + cost-guard | Observabilitas dan kontrol biaya |

### Dari PassGo ke AWS

| Di PassGo | Di Eventory (AWS) |
|-----------|----------------------|
| Backend Express di Azure App Service | AWS Lambda di belakang API Gateway |
| MongoDB Atlas | Amazon DynamoDB |
| Login JWT dan bcrypt | Amazon Cognito (JWT, grup `penyelenggara`) |
| Supabase Storage untuk poster | Amazon S3 + presigned URL |
| Frontend Next.js di Azure | Website statis di Amazon S3 + CloudFront |
| Log server | CloudWatch Logs, Dashboard, Alarm + SNS, X-Ray |
| GitHub Actions | AWS SAM (`template.yaml`) |
| Login Google | Belum dimasukkan (bisa lewat identity provider Google di Cognito) |
| Midtrans, tipe tiket bertingkat, pemindai QR | Belum dimasukkan |

### Resource

| Layanan | Resource | Fungsi |
|---------|----------|--------|
| API Gateway (HTTP API) | 1 API, 7 route, authorizer JWT Cognito | Pintu masuk semua request data |
| AWS Lambda (Python 3.12) | `eventory-event-service` | CRUD acara, alur status, aturan penyelenggara |
| AWS Lambda | `eventory-media-service` | Presigned URL untuk upload poster ke S3 |
| AWS Lambda | `eventory-presignup` | Trigger Cognito: akun baru langsung aktif |
| AWS Lambda | `eventory-cost-guard` | Pemutus biaya, dipicu AWS Budgets |
| AWS Lambda | `eventory-reminder` | Pengingat harian acara besok lewat SNS |
| EventBridge Scheduler | `eventory-reminder-daily` | `cron(0 7 * * ? *)` zona Asia/Jakarta |
| Amazon SQS | dead-letter queue reminder | Menyimpan pemanggilan pengingat yang gagal |
| Amazon DynamoDB | `eventory-events` (GSI `byStatus`, `byOrganizer`) | Data acara |
| Amazon Cognito | User Pool `eventory-users`, grup `penyelenggara` | Akun dan peran |
| Amazon S3 | bucket frontend, bucket poster, bucket artefak deploy | Semua privat (Block Public Access) |
| Amazon CloudFront | 1 distribusi, OAC | HTTPS untuk website dan `/photos/*` |
| IAM | 1 role per Lambda (dibuat SAM) | Least privilege |
| CloudWatch | log group per fungsi (7 hari), 3 alarm, dashboard `eventory` | Logging, monitoring |
| AWS X-Ray | tracing aktif di event-service dan media-service | Melacak latency per request |
| Amazon SNS | `eventory-alerts`, `eventory-cost-guard` | Email alarm dan pengingat, pemicu cost-guard |
| AWS Budgets | `eventory-max-1usd` | Email di USD 0,01, putus otomatis di USD 0,50 |
| *Direncanakan* | `booking-service` | Pemesanan tiket anti overselling, lihat `services/booking-service/` |

### Biaya

Semua resource dipilih supaya masuk kuota gratis AWS. Yang tidak punya kuota gratis di akun baru hanya API Gateway (USD 1 per 1 juta request) dan penyimpanan S3 (beberapa KB), yang untuk pemakaian tugas ini kurang dari USD 0,01. Tidak dipakai: NAT Gateway, RDS, KMS key sendiri, Secrets Manager, atau DynamoDB on-demand.

Kalau cost-guard sempat memutus aplikasi, nyalakan lagi dengan:

```bash
source .stack-outputs.env
aws lambda delete-function-concurrency --function-name eventory-event-service
aws lambda delete-function-concurrency --function-name eventory-media-service
aws apigatewayv2 update-stage --api-id "$(basename "$API_URL" | cut -d. -f1)" --stage-name '$default' \
  --default-route-settings ThrottlingBurstLimit=50,ThrottlingRateLimit=20
```

## Entitas dan endpoint

Entitas **Event** (tabel DynamoDB `eventory-events`, kunci `eventId`): `eventId`, `title`, `description`, `category`, `venue`, `startAt`, `price`, `quota`, `sold`, `posterUrl`, `organizerId`, `organizerName`, `status`, `createdAt`, `updatedAt`.

Semua endpoint ada di `API_URL` (API Gateway). Header `Authorization: Bearer <ID token Cognito>` wajib untuk route bertanda login.

| Operasi | Endpoint | Siapa | Sukses | Error |
|---------|----------|-------|--------|-------|
| Create | `POST /events` | penyelenggara | 201 (status `DRAFT`) | 400, 401, 403 |
| Read | `GET /events/{id}` | semua (draf tidak tampil) | 200 | 404 |
| Update | `PUT /events/{id}` | penyelenggara pemilik | 200 | 400, 401, 403, 404, 409 |
| Delete | `DELETE /events/{id}` | pemilik, hanya selama `DRAFT` | 204 | 401, 403, 404, 409 |
| (katalog) | `GET /events` | semua | 200 | - |
| (acara saya) | `GET /me/events` | login | 200 | 401 |
| (poster) | `POST /uploads` | login | 200 | 400, 401 |
| (daftar) | Cognito `SignUp` | semua | 200 | 400 (email sudah ada, password lemah) |
| (masuk) | Cognito `InitiateAuth` (`USER_PASSWORD_AUTH`) | semua | 200 + ID token | 400 |

Alur status mengikuti PassGo: `DRAFT` → `PUBLISHED` → `CANCELLED`. Acara yang sudah terbit tidak bisa kembali ke draf atau dihapus (409), dan acara yang dibatalkan tidak bisa diubah lagi. `sold` hanya akan diubah oleh booking-service, dan `quota` tidak boleh lebih kecil dari `sold`.

Nilai valid: `category` = SEMINAR, WORKSHOP, KONSER, LOMBA, LAINNYA; `price` = bilangan bulat >= 0 (0 = gratis); `quota` = bilangan bulat >= 1; `startAt` = tanggal ISO, misalnya `2026-12-20T09:00`.

## Struktur repository

```
├── template.yaml               seluruh infrastruktur (AWS SAM)
├── docs/                       diagram, design brief, evidence, sumber diagram
├── frontend/                   index.html, app.js, auth.js (Cognito), style.css, config.js
├── services/
│   ├── event-service/          src/handler.py, tests/, events/ (uji di console Lambda)
│   ├── media-service/          src/handler.py, tests/, events/
│   ├── presignup/              trigger Cognito PreSignUp
│   ├── cost-guard/             pemutus biaya dari AWS Budgets
│   ├── reminder/               pengingat harian (EventBridge Scheduler)
│   └── booking-service/        direncanakan
└── scripts/
    ├── deploy.sh               package + deploy stack, upload frontend
    ├── add_organizer.sh        memasukkan akun ke grup penyelenggara
    ├── smoke_test.sh           26 uji end-to-end, simpan output ke docs/evidence/
    ├── failure_test.sh         uji persistensi, keamanan, failure/recovery, alarm
    └── destroy.sh              hapus stack dan isi bucket
```

Dependensi: runtime Lambda hanya memakai `boto3` bawaan Python 3.12. Dependensi pengujian ada di `services/*/requirements-dev.txt` (`boto3`, `moto`, `pytest`). Untuk deploy: AWS CLI v2, `bash`, `curl`, `python3`.

## Deployment plan

1. Login AWS CLI ke akun kamu dan pilih region (contoh di sini `ap-southeast-2`):
   ```bash
   aws login            # atau jalankan semua langkah dari AWS CloudShell
   aws configure set region ap-southeast-2
   ```
   Pastikan akun bisa membuat IAM role, API Gateway, DynamoDB, dan Cognito. Sandbox AWS Academy Cloud Foundations tidak bisa (lihat bagian Riwayat).
2. Clone repository:
   ```bash
   git clone https://github.com/dnday/aws-eventory.git && cd aws-eventory
   chmod +x scripts/*.sh
   ```
3. Deploy (pertama kali sekitar 5 sampai 10 menit karena CloudFront):
   ```bash
   ALERT_EMAIL=emailkamu@contoh.com ./scripts/deploy.sh
   ```
   Script ini membuat bucket artefak, menjalankan `aws cloudformation package` dan `deploy` untuk `template.yaml` (stack `eventory`), menyimpan output stack ke `.stack-outputs.env`, lalu meng-upload frontend ke S3 (dengan `config.js` berisi URL API dan Cognito Client ID) dan me-refresh cache CloudFront.
4. Buka email dari **AWS Notifications** dan klik *Confirm subscription* supaya alarm terkirim.
5. Uji end-to-end:
   ```bash
   ./scripts/smoke_test.sh
   ```
   Hasil yang diharapkan: `Hasil: 26 lulus, 0 gagal`. Script mendaftarkan tiga akun uji lewat Cognito (dua penyelenggara dan satu peserta), menjalankan pengujian, lalu menghapus akun, acara, dan poster uji. Output tersimpan di `docs/evidence/smoke-test-output.txt`.

   Lalu uji persistensi, keamanan, dan kegagalan/pemulihan (sekitar 8 menit karena menunggu alarm):
   ```bash
   ./scripts/failure_test.sh
   ```
   Script ini memaksa cold start event-service lalu memastikan data di DynamoDB masih utuh, mencoba token yang diubah dan CORS dari domain asing, mematikan event-service (reserved concurrency 0) lalu memulihkannya, dan memicu alarm CloudWatch dengan error Lambda. Output tersimpan di `docs/evidence/failure-recovery-output.txt`.
6. Buka **Website URL** dari output `deploy.sh`, daftar akun, lalu jadikan akun itu penyelenggara:
   ```bash
   ./scripts/add_organizer.sh emailkamu@contoh.com
   ```
   Logout lalu login lagi, buat acara dengan poster, lalu klik **Terbitkan** supaya acara muncul di katalog.
7. Ambil screenshot sesuai daftar di [`docs/evidence/README.md`](docs/evidence/README.md).
8. Cleanup, lihat bagian berikut.

Kalau `deploy.sh` gagal, buka CloudFormation > stack `eventory` > tab **Events** untuk melihat resource mana yang ditolak.

## Cleanup

Setelah screenshot dan video demo selesai, hapus semua resource:

```bash
./scripts/destroy.sh   # ketik "ya" untuk konfirmasi
```

Script mengosongkan bucket frontend dan poster, menghapus stack `eventory` (Lambda, API Gateway, DynamoDB, Cognito, CloudFront, alarm, dashboard, SNS, budget, IAM role), lalu menghapus bucket artefak deploy. Cek di CloudFormation bahwa stack `eventory` sudah hilang dan di **Billing > Bills** bahwa tidak ada biaya berjalan.

## Pengujian lokal

Unit test memakai AWS tiruan (moto), tanpa akun AWS:

```bash
pip install -r services/event-service/requirements-dev.txt
pytest services
```

## Keamanan

- Token login dikeluarkan Cognito. API Gateway memverifikasi tanda tangan JWT, issuer, audience (Client ID Eventory), dan masa berlaku sebelum Lambda dipanggil; token palsu atau kedaluwarsa ditolak 401.
- Tampilan dibedakan per peran (tamu, peserta, penyelenggara), tetapi hak akses tetap diputuskan Lambda: grup `penyelenggara` untuk membuat acara, dan `organizerId` untuk mengubah atau menghapus.
- Password tidak pernah disimpan di aplikasi. Kebijakan password: minimal 8 karakter, huruf kecil, dan angka. `PreventUserExistenceErrors` aktif supaya login gagal tidak membocorkan email terdaftar.
- Setiap Lambda punya IAM role sendiri: event-service hanya CRUD ke tabel `eventory-events`, media-service hanya `s3:PutObject` ke `photos/*`, cost-guard hanya mengubah concurrency dua fungsi dan stage API.
- API dibatasi 20 request per detik (burst 50) dan CORS hanya mengizinkan domain CloudFront Eventory.
- Ketiga bucket S3 privat; hanya CloudFront (OAC, dibatasi ARN distribusi) yang boleh membaca frontend dan poster. Presigned URL berlaku 5 menit dan hanya untuk tipe gambar.
- DynamoDB dan S3 terenkripsi saat disimpan (kunci milik AWS). Semua koneksi memakai HTTPS. Tidak ada VPC kustom karena tidak ada resource privat.
- Tidak ada access key atau password di kode maupun repository.
- Batasan yang diketahui: akun baru langsung aktif tanpa verifikasi email (email bawaan Cognito dibatasi 50 per hari), dan login memakai `USER_PASSWORD_AUTH` (password dikirim ke Cognito lewat HTTPS, bukan SRP).

## Progres

- [x] Week 12: use case, desain arsitektur, entitas dan endpoint CRUD, template, starter code, frontend, script deploy dan uji
- [x] Week 12: versi sandbox AWS Academy (Function URL, S3, auth-service, LabRole), smoke test 21 lulus
- [x] Akhir: pindah ke API Gateway + DynamoDB + Cognito, 1 role per Lambda, CloudWatch Dashboard, X-Ray, Budgets + cost-guard
- [x] Akhir: uji persistensi, keamanan, dan failure/recovery
- [x] Akhir: pengingat harian dengan EventBridge Scheduler + SQS dead-letter queue
- [ ] Berikutnya: booking-service (pemesanan anti overselling dengan transaksi DynamoDB)
