use laravel::db::AnyTransaction;

pub async fn migrate(tx: &mut AnyTransaction<'_>) -> laravel::Result<()> {
    tx.schema()
        .create("claims", |table| {
            table.id();
            table.foreign_id("sale_round_id").constrained();
            table.foreign_id("user_id").index().constrained();
            table.timestamps();

            table.unique(["sale_round_id", "user_id"]);
        })
        .await
}
