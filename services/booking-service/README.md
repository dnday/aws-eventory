# booking-service (direncanakan)

Service pemesanan tiket. Belum dibangun. Konsepnya diambil dari PassGo dan memakai DynamoDB yang sudah ada.

- Tabel `eventory-bookings` (kunci `bookingId`, GSI per `userId`) berisi `eventId`, `userId`, `qty`, `ticketCode` (kode acak unik untuk QR), `status` (VALID / CHECKED_IN / VOID), `createdAt`.
- Route baru di API Gateway yang sama: `POST /events/{id}/bookings` (login), `GET /me/bookings` (login).
- Anti overselling: satu `TransactWriteItems` yang menaikkan `sold` di `eventory-events` dengan kondisi `status = PUBLISHED AND sold + :qty <= quota`, sekaligus menulis item booking. Kalau kuota habis atau acara berubah status, transaksi ditolak dan API mengembalikan 409.
- E-tiket ditampilkan di halaman "Tiket saya". Pengiriman email lewat Amazon SES.
- Pembayaran (Midtrans di PassGo) belum dimasukkan; tahap awal hanya untuk acara gratis atau bayar di tempat.
