# Bukti pengujian (arsitektur akhir)

Semua screenshot diambil pada 10 Desember 2026 dari akun AWS sendiri, region Asia Pacific (Sydney) `ap-southeast-2`, setelah stack `eventory` di-deploy dengan `./scripts/deploy.sh`. Email pribadi disamarkan. Screenshot versi sandbox Week 12 masih ada di riwayat Git (commit `f874c1d` dan sebelumnya).

| No | File | Isi | Membuktikan |
|----|------|-----|-------------|
| 1 | `01-console.png` | AWS Console, menu akun dengan *Monthly spend $0* | Lingkungan aktif, biaya nol |
| 2 | `02-cloudformation.png` | Stack `eventory` > Resources, semua `CREATE_COMPLETE` / `UPDATE_COMPLETE` | Infrastructure as Code (SAM) |
| 3 | `03-api-gateway-jwt.png` | HTTP API: authorizer `Cognito` tipe JWT, issuer User Pool. POST/PUT/DELETE memakai `JWT Auth`, GET publik | API endpoint + autentikasi |
| 4 | `04-lambda-functions.png` | Lima fungsi `eventory-*` (Python 3.12) | Compute |
| 5 | `05-dynamodb-items.png` | Tabel `eventory-events` berisi 4 acara demo | Persistensi data |
| 6 | `06-cognito-users.png` | User Pool `eventory-users`: akun penyelenggara dan peserta (Confirmed) | Manajemen akun |
| 7 | `07a-s3-buckets.png`, `07b-s3-block-public.png` | Tiga bucket di Sydney; bucket poster *Block all public access: On*, policy hanya untuk CloudFront `photos/*` | Storage + keamanan |
| 8 | `08-cloudfront-oac.png` | Distribusi CloudFront dengan dua origin S3 memakai OAC | CDN |
| 9 | `09-website-katalog.png`, `09b-website-dasbor-penyelenggara.png` | Website lewat URL CloudFront: katalog tiga acara terbit berposter, dan dasbor penyelenggara setelah login Cognito (3 terbit, 1 draf, tombol Ubah/Terbitkan/Batalkan) | End-to-end + peran |
| 10 | `10-smoke-test.png` (+ `smoke-test-output.txt`) | `./scripts/smoke_test.sh`: **26 lulus, 0 gagal** (daftar/login Cognito, CRUD, upload poster, 401/403/404) | Log API + keamanan |
| 11 | `11-failure-recovery.png` (+ `failure-recovery-output.txt`) | `./scripts/failure_test.sh`: **12 lulus, 0 gagal**: persistensi setelah cold start, token palsu 401, penyelenggara lain 403, CORS asing ditolak, event-service mati (503) lalu pulih tanpa kehilangan data, alarm berubah ke ALARM | Persistensi, keamanan, failure/recovery |
| 12 | `12-cloudwatch-dashboard.png` | Dashboard `eventory`: request dan error API, latency, invocation/error/throttle Lambda | Monitoring |
| 13 | `13a-cloudwatch-loggroup.png`, `13b-cloudwatch-logs.png` | Log group event-service (retensi 1 minggu) dan log event dengan TraceId X-Ray | Logging + tracing |
| 14 | `14-cloudwatch-alarms.png` | Tiga alarm; `eventory-event-service-errors` *In alarm* setelah uji error | Alarm + SNS |
| 15 | `15-eventbridge-scheduler.png` | Jadwal `eventory-reminder-daily`, cron 07.00 Asia/Jakarta, dengan retry dan SQS dead-letter queue | Penjadwalan serverless |
| 16 | `16a-budget.png`, `16b-budget-alerts.png` | Budget `eventory-max-1usd`: terpakai $0,00; alert di 1% dan 50% (pemicu cost-guard) | Kontrol biaya |
