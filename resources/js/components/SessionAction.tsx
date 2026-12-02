import { Form, Link } from '@inertiajs/react';

export default function SessionAction({ signedIn, loginHref = '/login' }: { signedIn: boolean; loginHref?: string }) {
    const classes =
        'inline-flex min-h-11 items-center rounded-lg border border-[#E9DED6] bg-white px-4 text-sm font-semibold text-[#BF360C] focus-visible:outline-2 focus-visible:outline-offset-2';

    if (!signedIn) {
        return (
            <Link href={loginHref} className={classes}>
                Masuk
            </Link>
        );
    }

    return (
        <Form action="/logout" method="post">
            {({ processing }) => (
                <button type="submit" disabled={processing} className={classes}>
                    {processing ? 'Sedang keluar…' : 'Keluar'}
                </button>
            )}
        </Form>
    );
}
