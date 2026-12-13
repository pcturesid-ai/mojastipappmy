// ===== Mode contoh: aktif selama config.js belum diisi. Data fiktif, tidak disimpan. =====
const DEMO = SUPABASE_URL.includes('GANTI');
function klienContoh() {
  const peran = document.title.includes('Admin') ? 'admin' : 'driver';
  const toko = { id: 1, nama: 'Warung Contoh', alamat: 'Jl. Contoh No. 1', lat: -6.2, lng: 106.8, aktif: true };
  const T = {
    pengaturan: [{ nama_app: 'Mojastip', kontak: 'Mode contoh', nomor_wa: '', tarif_dasar: 8000, km_dasar: 3, tarif_per_km: 2000, km_maks: 15, faktor_jarak: 1.3, biaya_tambahan: 0, tambahan_aktif: false, persen_driver: 80 }],
    tempat: [toko],
    produk: [['Nasi ayam geprek', 15000], ['Es teh manis', 5000], ['Mie goreng telur', 13000]].map(([nama, harga], i) => ({ id: i + 1, tempat_id: 1, nama, harga, aktif: true })),
    profil: [{ id: 'demo', nama: 'Driver Contoh', nomor_wa: '', peran, aktif: true, lat: -6.205, lng: 106.802, lokasi_waktu: new Date() }],
    pesanan: ['menunggu_konfirmasi', 'ditugaskan'].map((status, i) => ({ id: i + 1, nama: 'Pelanggan Contoh', nomor_wa: '', alamat: 'Jl. Contoh No. 2', catatan: '', lat: -6.21, lng: 106.81, dibuat: new Date(), status, driver_id: status === 'ditugaskan' ? 'demo' : null, jarak_km: 2, subtotal: 30000, ongkir: 8000, bagian_driver: 6400, total: 38000, tempat: toko, pesanan_item: [{ nama: 'Nasi ayam geprek', jumlah: 2 }] }))
  };
  if (peran === 'admin') T.profil[0].peran = 'driver';
  const tolak = { data: null, error: { message: 'Mode contoh: perubahan tidak disimpan.' } };
  const from = t => {
    let rows = T[t], satu = false, tulis = false;
    const o = {
      select: () => o, order: () => o, limit: () => o,
      eq: (k, v) => (rows = rows.filter(r => !(k in r) || r[k] === v || k === 'id'), o),
      in: (k, v) => (rows = rows.filter(r => v.includes(r[k])), o),
      insert: () => (tulis = true, o), update: () => (tulis = true, o),
      single: () => (satu = true, o), maybeSingle: () => (satu = true, o),
      then: (ok, no) => Promise.resolve(tulis ? tolak : { data: satu ? rows[0] : rows }).then(ok, no)
    };
    return o;
  };
  return {
    from,
    rpc: async f => f === 'lokasi_driver' ? { data: null } : tolak,
    auth: { getSession: async () => ({ data: { session: { user: { id: 'demo' } } } }), signOut: async () => {} }
  };
}
const db = DEMO ? klienContoh() : supabase.createClient(SUPABASE_URL, SUPABASE_KEY);
if (DEMO) document.body.insertAdjacentHTML('afterbegin', '<div style="background:#ffb629;color:#17201c;text-align:center;padding:6px;font-size:.85rem">Mode contoh · <a href="index.html">User</a> · <a href="admin.html">Admin</a> · <a href="driver.html">Driver</a></div>');
const $ = s => document.querySelector(s);
const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const rp = n => 'Rp' + Number(n || 0).toLocaleString('id-ID');
const waNo = n => String(n || '').replace(/\D/g, '').replace(/^0/, '62');
const waLink = (n, t) => `https://wa.me/${waNo(n)}?text=${encodeURIComponent(t || '')}`;
const peta = (lat, lng) => `https://www.google.com/maps/dir/?api=1&destination=${lat},${lng}`;
function km(a, b, c, d) {
  const r = x => x * Math.PI / 180;
  const h = Math.sin(r(c - a) / 2) ** 2 + Math.cos(r(a)) * Math.cos(r(c)) * Math.sin(r(d - b) / 2) ** 2;
  return 2 * 6371 * Math.asin(Math.min(1, Math.sqrt(h)));
}
const posisi = () => new Promise((ok, no) =>
  navigator.geolocation.getCurrentPosition(p => ok(p.coords), () => no(new Error('Izinkan akses lokasi di browser')),
    { enableHighAccuracy: true, timeout: 15000 }));
async function q(query) {
  const { data, error } = await query;
  if (error) { alert(error.message); throw error; }
  return data;
}
async function masuk(e) {
  e.preventDefault();
  const { error } = await db.auth.signInWithPassword({ email: e.target.email.value, password: e.target.password.value });
  if (error) return alert('Login gagal: ' + error.message);
  location.reload();
}
async function keluar() { await db.auth.signOut(); location.reload(); }
async function profilSaya(peran) {
  if (DEMO) return { id: 'demo', peran, aktif: true };
  const { data: { session } } = await db.auth.getSession();
  if (!session) return null;
  const { data } = await db.from('profil').select('*').eq('id', session.user.id).maybeSingle();
  return data && data.peran === peran && data.aktif ? data : null;
}
