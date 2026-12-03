use laravel::db::{AnyTransaction, col};

pub async fn migrate(tx: &mut AnyTransaction<'_>) -> laravel::Result<()> {
    tx.schema()
        .create("sale_rounds", |table| {
            table.id();
            table.big_integer("initial_stock");
            table.big_integer("remaining_stock");
            table.big_integer("stock_version").default(0_i64);
            table.timestamp("opens_at");
            table.timestamp("closes_at");
            table.timestamps();

            table.check("sale_rounds_initial_stock_check", col("initial_stock").gt(0));
            table.check(
                "sale_rounds_remaining_stock_check",
                col("remaining_stock").ge(0) & col("remaining_stock").le(col("initial_stock")),
            );
            table.check("sale_rounds_stock_version_check", col("stock_version").ge(0));
            table.check("sale_rounds_window_check", col("closes_at").gt(col("opens_at")));
        })
        .await
}
