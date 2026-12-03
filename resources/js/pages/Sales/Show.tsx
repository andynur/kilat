import { Head, Link } from '@inertiajs/react';
import { useRef, useState } from 'react';

import product from '../../../images/rona-mini.webp';
import KilatHeader from '../../components/KilatHeader';
import SessionAction from '../../components/SessionAction';
import { type Snapshot, useSale } from './live';

interface Props extends Snapshot {
    initialStock: number;
    signedIn: boolean;
    claimId: string | null;
}

const quantity = new Intl.NumberFormat('id-ID');
const digits = new Intl.NumberFormat('id-ID', { minimumIntegerDigits: 2, useGrouping: false });
const opening = new Intl.DateTimeFormat('id-ID', {
    dateStyle: 'long',
    timeStyle: 'short',
    timeZone: 'Asia/Jakarta',
});

const messages = {
    retry: 'Klaim belum terkonfirmasi. Coba lagi.',
    throttled: 'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.',
    scheduled: 'Sesi belum dibuka. Coba lagi saat sesi dimulai.',
    ended: 'Sesi berakhir.',
    sold_out: 'Stok habis.',
    expired: 'Sesi masuk berakhir. Muat ulang halaman untuk melanjutkan.',
    missing: 'Sesi penjualan tidak ditemukan.',
};

type Issue = keyof typeof messages;

export default function Show(props: Props) {
    return <Sale key={props.roundId + ':' + String(props.signedIn)} {...props} />;
}

function Sale(props: Props) {
    const { roundId, signedIn, initialStock } = props;
    const { stock, opensAt, closesAt, now, connected, stale, reconcile, hasLiveTransport } = useSale(props);
    const [confirmation, setConfirmation] = useState(props.claimId);
    const claimId = props.claimId ?? confirmation;
    const [pending, setPending] = useState(false);
    const submitting = useRef(false);
    const [issue, setIssue] = useState<Issue | null>(null);
    const [recovering, setRecovering] = useState(false);
    const salePath = `/sales/${roundId}`;
    const loginHref = `/login?sale=${roundId}`;
    const remaining = stock.remainingStock;
    const scheduled = now < opensAt;
    const ended = now >= closesAt || issue === 'ended';
    const soldOut = remaining === 0 || issue === 'sold_out';
    const seconds = Math.max(0, Math.ceil(((scheduled ? opensAt : closesAt) - now) / 1000));
    const clock = [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60];
    const canClaim = !scheduled && !ended && !soldOut && issue !== 'missing';
    const phase = scheduled ? 'Belum dimulai' : ended ? 'Sesi berakhir' : soldOut ? 'Stok habis' : 'Sedang berlangsung';
    const phaseLabel = scheduled ? 'Dimulai dalam' : !ended && !soldOut ? 'Berakhir dalam' : phase;
    const transportLabel = hasLiveTransport ? 'Menghubungkan ulang…' : 'Stok diperbarui berkala';
    const connectionLabel = stale ? 'Data stok belum diperbarui' : connected ? 'Stok tersambung' : transportLabel;
    const unavailable = Boolean(claimId) || pending || (!canClaim && !recovering && issue !== 'expired');
    const actionLabel = claimId
        ? 'Sudah diklaim'
        : pending
          ? 'Memproses klaim…'
          : issue === 'expired'
            ? 'Muat ulang halaman'
            : recovering || (canClaim && issue === 'throttled')
              ? 'Coba lagi'
              : 'Klaim 1 unit';
    const result = claimId ? 'Klaim berhasil' : pending ? 'Memproses klaim…' : issue ? messages[issue] : '';

    async function claim() {
        if (submitting.current || unavailable) return;
        if (issue === 'expired') {
            location.reload();
            return;
        }

        submitting.current = true;
        setPending(true);
        setIssue(null);
        try {
            const cookie = document.cookie.split('; ').find((entry) => entry.startsWith('XSRF-TOKEN='));
            const response = await fetch(`${salePath}/claims`, {
                method: 'POST',
                headers: {
                    Accept: 'application/json',
                    'X-XSRF-TOKEN': cookie ? decodeURIComponent(cookie.slice('XSRF-TOKEN='.length)) : '',
                },
                signal: AbortSignal.timeout(10_000),
            });

            if (response.status === 200 || response.status === 201) {
                const payload = (await response.json()) as { claimId?: string };
                if (!payload.claimId) throw new Error('Missing claim confirmation');
                setConfirmation(payload.claimId);
                setRecovering(false);
            } else if (response.status === 409) {
                const { reason } = (await response.json()) as { reason?: string };
                if (reason !== 'scheduled' && reason !== 'ended' && reason !== 'sold_out') {
                    throw new Error('Unknown claim conflict');
                }
                setIssue(reason);
                setRecovering(false);
            } else if (response.status === 401 || response.status === 419) {
                setIssue('expired');
            } else if (response.status === 404) {
                setIssue('missing');
                setRecovering(false);
            } else if (response.status === 429) {
                setIssue('throttled');
            } else {
                throw new Error('Claim request failed');
            }
        } catch {
            setIssue('retry');
            setRecovering(true);
        } finally {
            setPending(false);
            submitting.current = false;
            reconcile();
        }
    }

    return (
        <div className="kilat kilat-sale" lang="id">
            <Head title="Flash Sale Rona Mini" />
            <KilatHeader>
                <SessionAction signedIn={signedIn} loginHref={loginHref} />
            </KilatHeader>
            <main className="sale-panel">
                <div className="sale-intro">
                    <p className="sale-edition">
                        Flash Sale <span>· Sesi {roundId}</span>
                    </p>
                    <h1>Speaker Rona Mini</h1>
                    <p className="sale-variant">Speaker portabel · Terakota</p>
                    <div className="sale-countdown">
                        <div>
                            <p className="sale-countdown-label" id="sale-phase">
                                {phaseLabel}
                            </p>
                            <p className="sale-countdown-note">
                                {scheduled ? `${opening.format(opensAt)} WIB` : !ended && !soldOut ? phase : ''}
                            </p>
                        </div>
                        {!ended && (!soldOut || scheduled) && (
                            <div className="sale-clock" role="timer" aria-live="off" aria-label="Sisa waktu">
                                {clock.map((value, index) => (
                                    <div key={index}>
                                        <span>{digits.format(value)}</span>
                                        <small>{['jam', 'menit', 'detik'][index]}</small>
                                    </div>
                                ))}
                            </div>
                        )}
                    </div>
                </div>

                <img
                    className="sale-photo"
                    src={product}
                    width={1120}
                    height={840}
                    alt="Speaker Rona Mini warna terakota dengan kisi depan berwarna gelap"
                    fetchPriority="high"
                />

                <div className="sale-stock">
                    <div className="sale-stock-heading">
                        <h2>Stok tersisa</h2>
                        <p>
                            <strong>{quantity.format(remaining)}</strong> / {quantity.format(initialStock)} unit
                        </p>
                    </div>
                    <div
                        className="sale-stock-track"
                        role="progressbar"
                        aria-label="Stok tersisa"
                        aria-valuenow={remaining}
                        aria-valuemax={initialStock}
                    >
                        <div style={{ width: `${initialStock > 0 ? (remaining / initialStock) * 100 : 0}%` }} />
                    </div>
                    <p className={`sale-connection${connected && !stale ? ' is-live' : ''}`}>
                        {connectionLabel}
                        {stale && !connected && hasLiveTransport && ' · Menghubungkan ulang…'}
                    </p>
                    <p role="status" className="kilat-sr-only">
                        {phase}. {connectionLabel}.
                    </p>
                </div>

                <div className="sale-feedback" role="status">
                    {pending && <span className="kilat-sr-only">{result}</span>}
                    {!pending && result && (
                        <div className={`sale-result${claimId ? ' is-confirmed' : ''}`}>
                            <strong>{result}</strong>
                            {claimId && (
                                <p>
                                    Nomor konfirmasi <b>#{claimId}</b>
                                </p>
                            )}
                        </div>
                    )}
                </div>
                <div className="sale-actions">
                    <p className="sale-mobile-stock" aria-hidden="true">
                        Stok <strong>{quantity.format(remaining)}</strong>
                    </p>
                    {signedIn ? (
                        <button
                            type="button"
                            className="kilat-primary"
                            aria-describedby={!canClaim && !recovering && !claimId ? 'sale-phase' : undefined}
                            aria-disabled={unavailable}
                            onClick={() => void claim()}
                        >
                            {actionLabel}
                        </button>
                    ) : (
                        <Link
                            href={loginHref}
                            className="kilat-primary"
                            aria-describedby={!canClaim ? 'sale-phase' : undefined}
                            aria-disabled={!canClaim}
                            onClick={(event) => {
                                if (!canClaim) event.preventDefault();
                            }}
                        >
                            Masuk untuk klaim
                        </Link>
                    )}
                    <p className="sale-simulation">Simulasi penjualan, tanpa pembayaran.</p>
                </div>
            </main>
        </div>
    );
}
