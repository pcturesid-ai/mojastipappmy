# Pasang Mojastip (bisa dari HP)

1. supabase.com > New project.
2. SQL Editor > tempel isi `supabase.sql` > Run (sekali saja).
3. Authentication > Users > Add user (email + password, centang Auto Confirm) untuk admin.
4. SQL Editor, jalankan (ganti emailnya):
   insert into profil (id, nama, peran) select id, 'Admin', 'admin' from auth.users where email = 'email-admin@contoh.com';
5. Project Settings > API: salin Project URL dan publishable key ke `config.js`.
6. Upload semua file ke repo GitHub baru, lalu Import di Vercel (Framework: Other) > Deploy.
7. Buka /admin.html > Setelan (nomor WA), lalu isi Tempat dan Produk.
8. Driver: buat akunnya di Authentication, daftarkan di tab Driver, login di /driver.html.
