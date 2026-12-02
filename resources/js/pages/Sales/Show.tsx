import { Head, Link } from '@inertiajs/react';

import SessionAction from '../../components/SessionAction';

interface Props {
    roundId: string;
    remainingStock: number;
    signedIn: boolean;
    claimId: string | null;
}

export default function Show({ roundId, remainingStock, signedIn, claimId }: Props) {
    return (
        <main className="min-h-screen bg-[#FAF7F3] px-4 py-8 text-[#211915]" lang="id">
            <Head title={`Sesi ${roundId}`} />
            <div className="mx-auto grid max-w-xl gap-6">
                <header className="flex flex-wrap items-center justify-between gap-4">
                    <Link href="/" className="inline-flex min-h-11 items-center font-semibold text-[#BF360C]">
                        Kilat Engine
                    </Link>
                    <SessionAction signedIn={signedIn} />
                </header>
                <section className="grid gap-3 rounded-xl border border-[#E9DED6] bg-white p-6">
                    <h1 className="text-2xl font-semibold">Sesi {roundId}</h1>
                    <p>Stok tersisa {remainingStock.toLocaleString('id-ID')}</p>
                    {claimId && <p>Klaim berhasil. Nomor konfirmasi {claimId}.</p>}
                </section>
            </div>
        </main>
    );
}
