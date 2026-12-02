interface Props {
    error: {
        status: number;
        message: string;
    };
}

export default function Error({ error }: Props) {
    return (
        <div className="kilat grid place-items-center px-4">
            <main className="flex items-center gap-4 rounded-(--radius-panel) border border-(--divider) bg-(--surface) p-5">
                <span className="border-r border-(--divider) pr-4 text-lg font-semibold text-(--action)">
                    {error.status}
                </span>
                <p className="text-sm text-(--muted)">{error.message}</p>
            </main>
        </div>
    );
}
