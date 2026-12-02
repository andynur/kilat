import { Form, Head, Link } from '@inertiajs/react';

const inputClasses =
    'min-h-11 w-full rounded-lg border border-[#62564E] px-3 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#BF360C]';

export default function Login() {
    return (
        <main className="min-h-screen bg-[#FAF7F3] px-4 py-8 text-[#211915] sm:py-16" lang="id">
            <Head title="Masuk" />
            <section className="mx-auto grid w-full max-w-sm gap-6 rounded-xl border border-[#E9DED6] bg-white p-6">
                <Link href="/" className="inline-flex min-h-11 w-fit items-center font-semibold text-[#BF360C]">
                    Kilat Engine
                </Link>
                <h1 className="text-2xl font-semibold">Masuk dengan akun demo</h1>
                <Form action="/login" method="post" resetOnError={['password']} className="grid gap-4">
                    {({ errors, processing }) => (
                        <>
                            <div className="grid gap-2">
                                <label htmlFor="email">Email</label>
                                <input
                                    id="email"
                                    name="email"
                                    type="email"
                                    autoComplete="username"
                                    required
                                    aria-invalid={Boolean(errors.email)}
                                    aria-describedby={errors.email ? 'email-error' : undefined}
                                    className={inputClasses}
                                />
                                {errors.email && (
                                    <p id="email-error" role="alert" className="text-sm text-[#BF360C]">
                                        {errors.email}
                                    </p>
                                )}
                            </div>
                            <div className="grid gap-2">
                                <label htmlFor="password">Kata sandi</label>
                                <input
                                    id="password"
                                    name="password"
                                    type="password"
                                    autoComplete="current-password"
                                    required
                                    aria-invalid={Boolean(errors.password)}
                                    aria-describedby={errors.password ? 'password-error' : undefined}
                                    className={inputClasses}
                                />
                                {errors.password && (
                                    <p id="password-error" role="alert" className="text-sm text-[#BF360C]">
                                        {errors.password}
                                    </p>
                                )}
                            </div>
                            <button
                                type="submit"
                                disabled={processing}
                                className="min-h-11 rounded-lg bg-[#BF360C] px-4 font-semibold text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#BF360C]"
                            >
                                {processing ? 'Sedang masuk…' : 'Masuk'}
                            </button>
                        </>
                    )}
                </Form>
            </section>
        </main>
    );
}
