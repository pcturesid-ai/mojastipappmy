-- Mojastip: jalankan sekali di Supabase > SQL Editor (project baru)

create table pengaturan (
  id int primary key default 1 check (id = 1),
  nama_app text not null default 'Mojastip',
  nomor_wa text not null default '',          -- format 628xxxx
  kontak text not null default '',
  tarif_dasar int not null default 8000 check (tarif_dasar >= 0),
  km_dasar numeric not null default 3 check (km_dasar >= 0),
  tarif_per_km int not null default 2000 check (tarif_per_km >= 0),
  km_maks numeric not null default 15 check (km_maks > 0),
  faktor_jarak numeric not null default 1.3,  -- perkiraan jalan vs garis lurus
  biaya_tambahan int not null default 0 check (biaya_tambahan >= 0),
  tambahan_aktif boolean not null default false,
  persen_driver int not null default 80 check (persen_driver between 0 and 100)
);
insert into pengaturan (id) values (1);

create table profil (
  id uuid primary key references auth.users on delete cascade,
  nama text not null,
  nomor_wa text,
  peran text not null check (peran in ('admin','driver')),
  aktif boolean not null default true,
  lat double precision,
  lng double precision,
  lokasi_waktu timestamptz
);

create table tempat (
  id bigint generated always as identity primary key,
  nama text not null,
  alamat text not null default '',
  lat double precision not null,
  lng double precision not null,
  aktif boolean not null default true
);

create table produk (
  id bigint generated always as identity primary key,
  tempat_id bigint not null references tempat,
  nama text not null,
  harga int not null check (harga >= 0),
  aktif boolean not null default true
);

create table pesanan (
  id bigint generated always as identity primary key,
  dibuat timestamptz not null default now(),
  nama text not null,
  nomor_wa text not null,
  alamat text not null,
  catatan text not null default '',
  lat double precision not null,
  lng double precision not null,
  tempat_id bigint not null references tempat,
  jarak_km numeric not null,
  subtotal int not null,
  ongkir int not null,
  bagian_driver int not null,
  total int not null,
  status text not null default 'menunggu_konfirmasi' check (status in
    ('menunggu_konfirmasi','dikonfirmasi','ditugaskan','diambil','diantar','selesai','batal')),
  driver_id uuid references profil
);

create table pesanan_item (
  id bigint generated always as identity primary key,
  pesanan_id bigint not null references pesanan on delete cascade,
  nama text not null,
  harga int not null,
  jumlah int not null check (jumlah > 0)
);

-- ===== Hak akses =====
create function is_admin() returns boolean
language sql stable security definer set search_path = public as
$$ select exists(select 1 from profil where id = auth.uid() and peran = 'admin') $$;

alter table pengaturan enable row level security;
alter table profil enable row level security;
alter table tempat enable row level security;
alter table produk enable row level security;
alter table pesanan enable row level security;
alter table pesanan_item enable row level security;

create policy baca on pengaturan for select using (true);
create policy baca on tempat for select using (aktif);
create policy baca on produk for select using (aktif);
create policy diri on profil for select using (id = auth.uid());

create policy admin on pengaturan for all using (is_admin()) with check (is_admin());
create policy admin on profil for all using (is_admin()) with check (is_admin());
create policy admin on tempat for all using (is_admin()) with check (is_admin());
create policy admin on produk for all using (is_admin()) with check (is_admin());
create policy admin on pesanan for all using (is_admin()) with check (is_admin());
create policy admin on pesanan_item for all using (is_admin()) with check (is_admin());

create policy driver on pesanan for select using (driver_id = auth.uid());
create policy driver on pesanan_item for select using (
  exists(select 1 from pesanan p where p.id = pesanan_id and p.driver_id = auth.uid()));

-- ===== Buat pesanan (harga & ongkir dihitung di server) =====
create function buat_pesanan(
  p_nama text, p_wa text, p_alamat text, p_catatan text,
  p_lat double precision, p_lng double precision, p_items jsonb
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  s pengaturan; t tempat; v_id bigint; v_jarak numeric;
  v_sub int; v_ongkir int; v_jml_tempat int; v_valid int; v_tempat bigint;
begin
  if coalesce(trim(p_nama),'') = '' or coalesce(trim(p_wa),'') = ''
     or coalesce(trim(p_alamat),'') = '' then
    raise exception 'Nama, nomor WA, dan alamat wajib diisi';
  end if;
  if p_lat is null or p_lng is null or abs(p_lat) > 90 or abs(p_lng) > 180 then
    raise exception 'Lokasi belum valid';
  end if;
  if jsonb_typeof(p_items) is distinct from 'array'
     or jsonb_array_length(p_items) not between 1 and 30 then
    raise exception 'Keranjang tidak valid';
  end if;
  if exists(select 1 from jsonb_array_elements(p_items) i
            where coalesce((i->>'jumlah')::int, 0) not between 1 and 50) then
    raise exception 'Jumlah harus 1 sampai 50';
  end if;

  select count(*), count(distinct pr.tempat_id), min(pr.tempat_id),
         sum(pr.harga * (i->>'jumlah')::int)
    into v_valid, v_jml_tempat, v_tempat, v_sub
  from jsonb_array_elements(p_items) i
  join produk pr on pr.id = (i->>'id')::bigint and pr.aktif;

  if v_valid <> jsonb_array_length(p_items) then
    raise exception 'Ada produk yang sudah tidak tersedia';
  end if;
  if v_jml_tempat <> 1 then
    raise exception 'Satu pesanan hanya dari satu tempat';
  end if;

  select * into s from pengaturan where id = 1;
  select * into t from tempat where id = v_tempat and aktif;
  if not found then raise exception 'Tempat sedang tutup'; end if;

  v_jarak := round((2 * 6371 * asin(least(1, sqrt(
      power(sin(radians(p_lat - t.lat) / 2), 2) +
      cos(radians(t.lat)) * cos(radians(p_lat)) *
      power(sin(radians(p_lng - t.lng) / 2), 2)
    ))))::numeric * s.faktor_jarak, 1);

  if v_jarak > s.km_maks then
    raise exception 'Di luar jangkauan (% km)', v_jarak;
  end if;

  v_ongkir := s.tarif_dasar
    + ceil(greatest(v_jarak - s.km_dasar, 0))::int * s.tarif_per_km
    + case when s.tambahan_aktif then s.biaya_tambahan else 0 end;

  insert into pesanan (nama, nomor_wa, alamat, catatan, lat, lng, tempat_id,
                       jarak_km, subtotal, ongkir, bagian_driver, total)
  values (left(p_nama,80), left(p_wa,20), left(p_alamat,300), left(coalesce(p_catatan,''),300),
          p_lat, p_lng, v_tempat, v_jarak, v_sub, v_ongkir,
          v_ongkir * s.persen_driver / 100, v_sub + v_ongkir)
  returning id into v_id;

  insert into pesanan_item (pesanan_id, nama, harga, jumlah)
  select v_id, pr.nama, pr.harga, (i->>'jumlah')::int
  from jsonb_array_elements(p_items) i
  join produk pr on pr.id = (i->>'id')::bigint;

  return jsonb_build_object('id', v_id, 'jarak_km', v_jarak,
    'subtotal', v_sub, 'ongkir', v_ongkir, 'total', v_sub + v_ongkir);
end $$;

-- Driver hanya boleh mengubah status pesanannya sendiri
create function ubah_status(p_id bigint, p_status text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update pesanan set status = p_status
  where id = p_id and driver_id = auth.uid() and (
    (status = 'ditugaskan' and p_status = 'diambil') or
    (status = 'diambil' and p_status = 'diantar') or
    (status = 'diantar' and p_status = 'selesai'));
  if not found then raise exception 'Status tidak bisa diubah'; end if;
end $$;

revoke execute on function ubah_status(bigint, text) from public, anon;
grant execute on function ubah_status(bigint, text) to authenticated;

-- Admin mendaftarkan driver berdasarkan email akun yang sudah dibuat
create function tambah_driver(p_email text, p_nama text, p_wa text) returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not is_admin() then raise exception 'Khusus admin'; end if;
  select id into v_id from auth.users where lower(email) = lower(trim(p_email));
  if v_id is null then raise exception 'Email belum dibuat di Authentication'; end if;
  insert into profil (id, nama, nomor_wa, peran) values (v_id, p_nama, p_wa, 'driver')
  on conflict (id) do update set nama = excluded.nama, nomor_wa = excluded.nomor_wa, aktif = true;
end $$;

create function lokasi_driver(p_lat double precision, p_lng double precision) returns void
language sql security definer set search_path = public as
$$ update profil set lat = p_lat, lng = p_lng, lokasi_waktu = now()
   where id = auth.uid() and peran = 'driver' $$;

revoke execute on function tambah_driver(text, text, text), lokasi_driver(double precision, double precision) from public, anon;
grant execute on function tambah_driver(text, text, text), lokasi_driver(double precision, double precision) to authenticated;
grant execute on function is_admin() to anon, authenticated;
grant execute on function buat_pesanan(text, text, text, text, double precision, double precision, jsonb) to anon, authenticated;

-- Izin tabel (baris tetap dibatasi aturan di atas)
grant usage on schema public to anon, authenticated;
grant select on pengaturan, tempat, produk to anon;
grant select, insert, update, delete on pengaturan, profil, tempat, produk, pesanan, pesanan_item to authenticated;
