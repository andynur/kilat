import { Link } from '@inertiajs/react';
import type { ReactNode } from 'react';

export default function KilatHeader({ children }: { children?: ReactNode }) {
    return (
        <header className="kilat-header">
            <div>
                <Link className="kilat-wordmark" href="/" aria-label="Kilat Engine, beranda">
                    Kilat<span>Engine</span>
                </Link>
                {children}
            </div>
        </header>
    );
}
