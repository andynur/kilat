pub async fn store() -> laravel::Result<()> {
    // FS-03 adds the stock transaction behind this route's access middleware.
    Err(laravel::abort(501))
}
