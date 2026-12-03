import { useState } from 'react';

const number = new Intl.NumberFormat('id-ID');
const tiers = [
    { connections: 100, deliveries: 1_000, latency: [241, 267] },
    { connections: 500, deliveries: 5_000, latency: [509, 535] },
    { connections: 1_000, deliveries: 10_000, latency: [315, 341] },
];

const metrics = [
    { key: 'deliveries', label: 'Pesan diterima' },
    { key: 'latency', label: 'Latensi p95' },
] as const;

const scenarios = [
    {
        key: 'http',
        label: 'Klaim saja',
        heading: '200 akun · tanpa koneksi WebSocket',
        response: '2,59 dtk',
        queue: '2,10 dtk',
        deliveryLabel: 'Pembaruan via WSS',
        delivery: '—',
    },
    {
        key: 'combined',
        label: 'Klaim + WebSocket',
        heading: '200 akun · 1.000 koneksi WSS',
        response: '4,15 dtk',
        queue: '2,46 dtk',
        deliveryLabel: 'Commit ke klien p95',
        delivery: '4,61–5,29 dtk',
    },
] as const;

export default function BenchmarkResults() {
    const [metric, setMetric] = useState<(typeof metrics)[number]['key']>('deliveries');
    const [selected, setSelected] = useState(2);
    const [scenario, setScenario] = useState<(typeof scenarios)[number]['key']>('combined');
    const tier = tiers[selected];
    const workload = scenarios[scenario === 'http' ? 0 : 1];

    return (
        <section className="landing-benchmark" id="studi-kasus" aria-labelledby="benchmark-title">
            <header className="benchmark-heading">
                <h2 id="benchmark-title">Hasil uji flash sale</h2>
                <p>Pengukuran eksternal di VPS staging 2 vCPU dan 2 GB RAM, 3 Desember 2026.</p>
            </header>

            <div className="benchmark-fanout">
                <div className="benchmark-chart">
                    <div className="benchmark-toolbar">
                        <h3>Pengiriman pesan WebSocket</h3>
                        <div className="benchmark-switch" role="group" aria-label="Metrik grafik">
                            {metrics.map(({ key, label }) => (
                                <button
                                    key={key}
                                    type="button"
                                    aria-pressed={metric === key}
                                    onClick={() => setMetric(key)}
                                >
                                    {label}
                                </button>
                            ))}
                        </div>
                    </div>

                    <div className="benchmark-bars" role="group" aria-label="Pilih jumlah koneksi">
                        {tiers.map(({ connections, deliveries, latency }, index) => (
                            <button
                                key={connections}
                                type="button"
                                className="benchmark-bar"
                                aria-pressed={selected === index}
                                onClick={() => setSelected(index)}
                            >
                                <span>{number.format(connections)} koneksi</span>
                                <span className="benchmark-bar-value">
                                    {metric === 'deliveries'
                                        ? number.format(deliveries)
                                        : `${latency[0]}–${latency[1]} ms`}
                                </span>
                                <span className="benchmark-track" aria-hidden="true">
                                    <span
                                        className="benchmark-fill"
                                        style={{
                                            transform: `scaleX(${metric === 'deliveries' ? deliveries / 10_000 : latency[1] / 600})`,
                                        }}
                                    />
                                </span>
                            </button>
                        ))}
                    </div>
                    <p className="benchmark-caption">
                        {metric === 'deliveries'
                            ? 'Skala 0–10.000 pesan uji. Setiap tier diamati selama 5 menit setelah semua koneksi tersambung.'
                            : 'Skala 0–600 ms. Panjang batang menunjukkan batas atas rentang p95 dari publikasi hingga penerimaan.'}
                    </p>
                </div>

                <div className="benchmark-readout" aria-live="polite" aria-atomic="true">
                    <p>{number.format(tier.connections)} koneksi WSS</p>
                    <strong>{number.format(tier.deliveries)}</strong>
                    <p>dari {number.format(tier.deliveries)} pesan diterima</p>
                    <dl>
                        <div>
                            <dt>Koneksi putus</dt>
                            <dd>0</dd>
                        </div>
                        <div>
                            <dt>Latensi p95</dt>
                            <dd>
                                {tier.latency[0]}–{tier.latency[1]} ms
                            </dd>
                        </div>
                    </dl>
                </div>
            </div>

            <div className="benchmark-workload">
                <div className="benchmark-toolbar">
                    <h3>Burst 200 klaim</h3>
                    <div className="benchmark-switch" role="group" aria-label="Skenario uji klaim">
                        {scenarios.map(({ key, label }) => (
                            <button
                                key={key}
                                type="button"
                                aria-pressed={scenario === key}
                                onClick={() => setScenario(key)}
                            >
                                {label}
                            </button>
                        ))}
                    </div>
                </div>
                <div aria-live="polite" aria-atomic="true">
                    <div key={scenario} className="benchmark-workload-result">
                        <p>{workload.heading}</p>
                        <div className="benchmark-outcomes">
                            <span>
                                <strong>100</strong> klaim berhasil
                            </span>
                            <span>
                                <strong>100</strong> respons stok habis
                            </span>
                        </div>
                        <dl className="benchmark-times">
                            <div>
                                <dt>Respons HTTP p95</dt>
                                <dd>{workload.response}</dd>
                            </div>
                            <div>
                                <dt>Tunggu antrean p95</dt>
                                <dd>{workload.queue}</dd>
                            </div>
                            <div>
                                <dt>{workload.deliveryLabel}</dt>
                                <dd>{workload.delivery}</dd>
                            </div>
                        </dl>
                        <p className="benchmark-caption">
                            Stok akhir 0, versi 100.
                            {scenario === 'combined' && ' Seluruh 100.000 pembaruan diterima tanpa koneksi putus.'}
                        </p>
                    </div>
                </div>
            </div>

            <details className="benchmark-method">
                <summary>Metode, pemulihan, dan batas demo</summary>
                <p>
                    Percobaan awal menyambungkan 99 dari 100 klien. Semua tier lulus setelah laju pembukaan diturunkan
                    menjadi 10 koneksi per 100 ms. p95 menandai waktu yang mencakup 95% pengamatan.
                </p>
                <p>
                    Klaim tetap tercatat saat Reverb atau worker dihentikan. Setelah layanan kembali, halaman memulihkan
                    stok melalui snapshot dan menerima pembaruan langsung berikutnya.
                </p>
                <p>
                    Uji hingga 1.000 koneksi memakai Reverb bawaan Laravel Rust. Demo publik memakai Reverb Laravel PHP
                    dengan batas 500 koneksi dan akun demo bersama.
                </p>
            </details>

            <section className="benchmark-workload" aria-labelledby="php-reverb-title">
                <div className="benchmark-toolbar">
                    <h3 id="php-reverb-title">Uji lanjutan Reverb PHP</h3>
                </div>
                <p className="benchmark-caption">
                    Versi 1.14.0, sama dengan demo publik. Setiap tier diuji selama 5 menit di lingkungan terpisah.
                </p>
                <dl className="benchmark-times">
                    <div>
                        <dt>100 koneksi</dt>
                        <dd>1.000/1.000 pesan</dd>
                        <dd>p95 244–270 ms</dd>
                    </div>
                    <div>
                        <dt>500 koneksi</dt>
                        <dd>5.000/5.000 pesan</dd>
                        <dd>p95 501–527 ms</dd>
                    </div>
                </dl>
                <p className="benchmark-caption">Kedua tier mencatat 0 koneksi putus dan 0 error protokol.</p>
                <p className="benchmark-caption">
                    Saat 500 koneksi menerima pembaruan dari 200 klaim, 100 klaim berhasil dan 100 mendapat respons stok
                    habis. Seluruh 50.000 pembaruan diterima. P95 respons HTTP 2,58 detik dan p95 commit ke klien
                    2,87–3,28 detik.
                </p>
            </section>
        </section>
    );
}
