import { Form, Head, Link } from '@inertiajs/react';
import { useRef } from 'react';

import KilatHeader from '../../components/KilatHeader';

export default function Login({ roundId }: { roundId: string | null }) {
    const email = useRef<HTMLInputElement>(null);
    const password = useRef<HTMLInputElement>(null);
    const action = roundId ? `/login?sale=${roundId}` : '/login';

    return (
        <div className="kilat" lang="id">
            <Head title="Masuk" />
            <KilatHeader />
            <main className="kilat-login">
                <Link className="kilat-back" href={roundId ? `/sales/${roundId}` : '/'}>
                    {roundId ? 'Kembali ke sesi' : 'Kembali ke beranda'}
                </Link>
                <section className="kilat-login-panel" aria-labelledby="login-title">
                    <h1 id="login-title">Masuk ke Kilat</h1>
                    <p>Gunakan akun demo untuk mengikuti flash sale.</p>
                    <Form
                        action={action}
                        method="post"
                        resetOnError={['password']}
                        onError={(errors) => (errors.email ? email : password).current?.focus()}
                    >
                        {({ errors, processing }) => (
                            <>
                                <div className="kilat-field">
                                    <label htmlFor="email">Email</label>
                                    <input
                                        ref={email}
                                        id="email"
                                        name="email"
                                        type="email"
                                        autoComplete="username"
                                        maxLength={254}
                                        required
                                        aria-invalid={Boolean(errors.email)}
                                        aria-describedby={errors.email ? 'email-error' : undefined}
                                    />
                                    {errors.email && <p id="email-error">Periksa email dan kata sandi akun demo.</p>}
                                </div>
                                <div className="kilat-field">
                                    <label htmlFor="password">Kata sandi</label>
                                    <input
                                        ref={password}
                                        id="password"
                                        name="password"
                                        type="password"
                                        autoComplete="current-password"
                                        required
                                        aria-invalid={Boolean(errors.password)}
                                        aria-describedby={errors.password ? 'password-error' : undefined}
                                    />
                                    {errors.password && <p id="password-error">Periksa kata sandi akun demo.</p>}
                                </div>
                                <button
                                    type="submit"
                                    className="kilat-primary"
                                    aria-disabled={processing}
                                    disabled={processing}
                                >
                                    {processing ? 'Sedang masuk…' : 'Masuk'}
                                </button>
                            </>
                        )}
                    </Form>
                </section>
            </main>
        </div>
    );
}
