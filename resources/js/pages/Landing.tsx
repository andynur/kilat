import { Head, Link } from '@inertiajs/react';

import product from '../../images/rona-mini.webp';
import BenchmarkResults from '../components/BenchmarkResults';
import KilatHeader from '../components/KilatHeader';
import SessionAction from '../components/SessionAction';

type Props = {
    laravelVersion: string;
    signedIn: boolean;
    demo: { roundId: string; email: string; password: string } | null;
};

export default function Landing({ laravelVersion, signedIn, demo }: Props) {
    const saleHref = demo ? `/sales/${demo.roundId}` : null;
    const loginHref = demo ? `/login?sale=${demo.roundId}` : '/login';

    return (
        <div className="kilat" lang="id">
            <Head title="Kilat Engine · Simulasi flash sale">
                <meta
                    head-key="description"
                    name="description"
                    content="Coba Kilat Engine, simulasi flash sale dengan klaim stok serentak dan pembaruan real-time."
                />
            </Head>
            <KilatHeader>
                <SessionAction signedIn={signedIn} loginHref={loginHref} />
            </KilatHeader>

            <main className="landing-shell">
                <section className="landing-hero" aria-labelledby="landing-title">
                    <div className="landing-campaign">
                        <p className="landing-label">Proyek portofolio</p>
                        <h1 id="landing-title">
                            Flash sale, <span>stok real-time.</span>
                        </h1>
                        <p className="landing-intro">
                            Kilat Engine memperagakan apa yang terjadi saat banyak peserta berebut stok yang sama. Coba
                            klaim satu unit dan lihat jumlah stok berubah di tab lain.
                        </p>
                        <div className="landing-actions">
                            {demo ? (
                                <a className="kilat-primary" href="#akun-demo">
                                    Coba demo
                                </a>
                            ) : (
                                <Link className="kilat-primary" href={loginHref}>
                                    Masuk
                                </Link>
                            )}
                            {saleHref && (
                                <Link className="kilat-back" href={saleHref}>
                                    Lihat sesi flash sale
                                </Link>
                            )}
                        </div>
                    </div>
                    <figure className="landing-product">
                        <img
                            src={product}
                            width={1120}
                            height={840}
                            alt="Speaker Rona Mini warna terakota dengan kisi depan gelap"
                            fetchPriority="high"
                        />
                        <figcaption>
                            <strong>Speaker Rona Mini</strong>
                            <span>Produk simulasi</span>
                        </figcaption>
                    </figure>
                </section>

                {demo && saleHref && (
                    <section className="landing-demo" id="akun-demo" aria-labelledby="demo-title">
                        <div>
                            <h2 id="demo-title">Coba sebagai peserta</h2>
                            <p>Gunakan email dan kata sandi demo, lalu pilih “Klaim 1 unit” di sesi flash sale.</p>
                            <p>
                                Akun ini dipakai bersama dan mendapat satu klaim per sesi. Konfirmasi bisa muncul jika
                                peserta lain sudah mengklaim.
                            </p>
                        </div>
                        <div className="landing-account">
                            <dl>
                                <div>
                                    <dt>Email</dt>
                                    <dd>
                                        <code>{demo.email}</code>
                                    </dd>
                                </div>
                                <div>
                                    <dt>Kata sandi</dt>
                                    <dd>
                                        <code>{demo.password}</code>
                                    </dd>
                                </div>
                            </dl>
                            <Link className="kilat-primary" href={signedIn ? saleHref : loginHref}>
                                {signedIn ? 'Buka sesi flash sale' : 'Masuk ke sesi demo'}
                            </Link>
                        </div>
                    </section>
                )}

                <BenchmarkResults />

                <section className="landing-details" aria-labelledby="implementation-title">
                    <div>
                        <h2 id="implementation-title">Di balik satu klaim</h2>
                        <p>Laravel Rust {laravelVersion} · SQLite · React</p>
                    </div>
                    <dl>
                        <div>
                            <dt>Stok terlindungi</dt>
                            <dd>
                                Satu transaksi mengurangi stok dan menyimpan klaim. Setiap akun bisa mengklaim satu unit
                                per sesi.
                            </dd>
                        </div>
                        <div>
                            <dt>Pembaruan stok langsung</dt>
                            <dd>
                                Setelah transaksi berhasil, antrean mengirim stok terbaru ke pengunjung melalui
                                WebSocket.
                            </dd>
                        </div>
                        <div>
                            <dt>Konfirmasi tersimpan</dt>
                            <dd>
                                Klaim yang berhasil tetap dapat dilihat setelah halaman dimuat ulang atau koneksi
                                terputus.
                            </dd>
                        </div>
                    </dl>
                </section>
            </main>
            <footer className="landing-footer">
                <span>Kilat Engine · Simulasi flash sale tanpa transaksi pembayaran</span>
                <a className="kilat-back" href="#studi-kasus">
                    Lihat hasil uji
                </a>
            </footer>
        </div>
    );
}
