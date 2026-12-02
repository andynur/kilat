import '../css/app.css';
import { createInertiaApp, router } from '@inertiajs/react';

void createInertiaApp({
    serverHead: true,
    progress: {
        color: 'var(--kilat-brand)',
    },
});

if (typeof document !== 'undefined') {
    router.on('navigate', ({ detail: { page } }) => {
        document.documentElement.lang = ['Landing', 'Sales/Show', 'Auth/Login'].includes(page.component) ? 'id' : 'en';
    });
}

if (import.meta.env.DEV && typeof document !== 'undefined') {
    document.addEventListener('laravel:restarted', (event) => {
        event.preventDefault();
        router.reload();
    });
}
