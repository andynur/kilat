use app::models::{Claim, SaleRound, User};
use laravel::model::create;
use laravel::testing::prelude::*;
use laravel::time::Timestamp;
use laravel::{db, hash};

const CREATE_ROUND: &str = "sales:round:create --opens-at=2026-12-03T08:00:00+07:00";

#[laravel::test]
async fn fixture_rounds_have_fresh_ids_and_reproducible_stock_and_windows(app: Application) -> laravel::Result<()> {
    app.command(CREATE_ROUND)
        .await
        .assert_successful()
        .assert_output_contains("1");
    app.command(CREATE_ROUND)
        .await
        .assert_successful()
        .assert_output_contains("2");
    app.command("sales:round:list")
        .await
        .assert_successful()
        .assert_output_contains("Opens (UTC)")
        .assert_output_contains("100");

    let rounds = SaleRound::all().await?;
    assert_eq!(rounds.len(), 2);
    assert_ne!(rounds[0].id, rounds[1].id);
    let opens_at: Timestamp = "2026-12-03T01:00:00Z".parse()?;
    let closes_at: Timestamp = "2026-12-03T01:01:00Z".parse()?;
    for round in rounds {
        assert_eq!(round.initial_stock, 100);
        assert_eq!(round.remaining_stock, 100);
        assert_eq!(round.stock_version, 0);
        assert_eq!(round.opens_at, opens_at);
        assert_eq!(round.closes_at, closes_at);
    }
    Ok(())
}

#[laravel::test]
async fn provisioning_accounts_is_repeatable_and_preserves_existing_credentials(
    app: Application,
) -> laravel::Result<()> {
    app.command("sales:accounts:provision --count=2")
        .expects_password("Choose a demo account password", "fixture-password")
        .await
        .assert_successful()
        .assert_output_missing("fixture-password")
        .assert_error_output_missing("fixture-password");
    let before = User::query()
        .filter(User::email.eq("demo-1@example.test"))
        .first_or_fail()
        .await?;
    assert!(hash::check("fixture-password", &before.password).await);

    app.command("sales:accounts:provision --count=3")
        .expects_password("Choose a demo account password", "another-fixture-password")
        .await
        .assert_successful();

    assert_eq!(User::query().count().await?, 3);
    let existing = User::find_or_fail(before.id).await?;
    let added = User::query()
        .filter(User::email.eq("demo-3@example.test"))
        .first_or_fail()
        .await?;
    assert!(hash::check("fixture-password", &existing.password).await);
    assert!(hash::check("another-fixture-password", &added.password).await);
    Ok(())
}

#[laravel::test]
async fn sqlite_enforces_round_stock_bounds_and_claim_integrity(app: Application) -> laravel::Result<()> {
    app.command(CREATE_ROUND).await.assert_successful();
    app.command(CREATE_ROUND).await.assert_successful();
    let round_id = 1_i64;
    let other_round_id = 2_i64;
    let user_id = User::factory().create().await?.id;
    let other_user_id = User::factory().create().await?.id;

    for stock in [-1_i64, 101] {
        let result = db::query!("UPDATE sale_rounds SET remaining_stock = {stock} WHERE id = {round_id}")
            .update()
            .await;
        assert!(db::is_check_violation(&result.unwrap_err()));
    }
    db::query!("UPDATE sale_rounds SET remaining_stock = 0 WHERE id = {round_id}")
        .update()
        .await?;
    assert_eq!(SaleRound::find_or_fail(round_id).await?.remaining_stock, 0);

    for (sale_round_id, user_id) in [
        (round_id, user_id),
        (round_id, other_user_id),
        (other_round_id, user_id),
    ] {
        create!(Claim { sale_round_id, user_id }).await?;
    }
    let duplicate = create!(Claim {
        sale_round_id: round_id,
        user_id
    })
    .await
    .unwrap_err();
    assert!(db::is_unique_violation(&duplicate));

    for (sale_round_id, user_id) in [(999_i64, user_id), (round_id, 999_i64)] {
        let orphan = create!(Claim { sale_round_id, user_id }).await.unwrap_err();
        assert!(db::is_foreign_key_violation(&orphan));
    }
    Ok(())
}
