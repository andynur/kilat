import { Form, Link } from '@inertiajs/react';

export default function SessionAction({ signedIn, loginHref = '/login' }: { signedIn: boolean; loginHref?: string }) {
    if (!signedIn) {
        return (
            <Link href={loginHref} className="kilat-session-action">
                Masuk
            </Link>
        );
    }

    return (
        <Form action="/logout" method="post">
            {({ processing }) => (
                <button type="submit" disabled={processing} className="kilat-session-action">
                    {processing ? 'Sedang keluar…' : 'Keluar'}
                </button>
            )}
        </Form>
    );
}
