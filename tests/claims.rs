use app::events::StockUpdated;
use app::models::{Claim, SaleRound, User};
use laravel::model::create;
use laravel::testing::prelude::*;
use laravel::time::Timestamp;
use laravel::{broadcast, db};

#[laravel::test]
async fn claims_obey_exact_boundaries_and_remain_recoverable(app: Application) -> laravel::Result<()> {
    let round = round(2).await?;
    let url = format!("/sales/{}/claims", round.id);
    let first = User::factory().create().await?;
    let second = User::factory().create().await?;

    let before_open: Timestamp = "2026-12-03T00:59:59.999999999Z".parse()?;
    {
        let _clock = app.travel_to(before_open);
        app.post(&url)
            .acting_as(&first)
            .header("Accept", "application/json")
            .await
            .assert_status(409)
            .assert_exact_json(json!({ "reason": "scheduled" }));
    }

    let confirmation = {
        let _clock = app.travel_to(round.opens_at);
        let response = app
            .post(&url)
            .acting_as(&first)
            .json(json!({ "user_id": second.id }))
            .await;
        response.assert_status(201);
        let claim = Claim::query().first_or_fail().await?;
        assert_eq!(claim.user_id, first.id);
        let confirmation = json!({ "claimId": claim.id.to_string() });
        response.assert_exact_json(&confirmation);
        assert!(response.header("Cache-Control").unwrap().contains("no-store"));
        confirmation
    };

    {
        let _clock = app.travel_to(round.closes_at);
        app.post(&url)
            .acting_as(&second)
            .header("Accept", "application/json")
            .await
            .assert_status(409)
            .assert_exact_json(json!({ "reason": "ended" }));
        app.post(&url)
            .acting_as(&first)
            .header("Accept", "application/json")
            .await
            .assert_ok()
            .assert_exact_json(&confirmation);
    }

    let round = SaleRound::find_or_fail(round.id).await?;
    assert_eq!((round.remaining_stock, round.stock_version), (1, 1));
    assert_eq!(Claim::query().count().await?, 1);
    Ok(())
}

#[laravel::test]
async fn sold_out_round_keeps_confirmation_and_exposes_only_public_snapshot(app: Application) -> laravel::Result<()> {
    let round = round(1).await?;
    let last_instant: Timestamp = "2026-12-03T01:00:59.999999999Z".parse()?;
    let _clock = app.travel_to(last_instant);
    let first = User::factory().create().await?;
    let second = User::factory().create().await?;
    let sale = format!("/sales/{}", round.id);
    let claims = format!("{sale}/claims");
    let snapshot = format!("{sale}/snapshot");

    let response = app
        .post(&claims)
        .acting_as(&first)
        .header("Accept", "application/json")
        .await;
    response.assert_status(201);
    let confirmation = response.json();
    app.post(&claims)
        .acting_as(&first)
        .header("Accept", "application/json")
        .await
        .assert_ok()
        .assert_exact_json(&confirmation);
    app.post(&claims)
        .acting_as(&second)
        .header("Accept", "application/json")
        .await
        .assert_status(409)
        .assert_exact_json(json!({ "reason": "sold_out" }));

    let expected = json!({
        "roundId": round.id.to_string(),
        "opensAt": round.opens_at,
        "closesAt": round.closes_at,
        "serverTime": last_instant,
        "remainingStock": 0,
        "stockVersion": 1,
    });
    let guest = app.get(&snapshot).header("Accept", "application/json").await;
    let viewer = app
        .get(&snapshot)
        .acting_as(&first)
        .header("Accept", "application/json")
        .await;
    for response in [guest, viewer] {
        response.assert_ok().assert_exact_json(&expected);
        assert!(response.header("Cache-Control").unwrap().contains("no-store"));
    }

    app.get(&sale)
        .acting_as(&first)
        .await
        .assert_ok()
        .assert_inertia()
        .component("Sales/Show")
        .equals("opensAt", round.opens_at)
        .equals("closesAt", round.closes_at)
        .equals("serverTime", last_instant)
        .equals("remainingStock", 0)
        .equals("stockVersion", 1)
        .equals("claimId", &confirmation["claimId"]);
    app.get("/sales/999/snapshot")
        .header("Accept", "application/json")
        .await
        .assert_status(404);
    app.post("/sales/999/claims")
        .acting_as(&first)
        .header("Accept", "application/json")
        .await
        .assert_status(404);
    Ok(())
}

#[laravel::test]
async fn failed_claim_insert_rolls_back_stock_and_version(app: Application) -> laravel::Result<()> {
    let broadcasts = broadcast::fake();
    let round = round(1).await?;
    let user = User::factory().create().await?;
    let _clock = app.travel_to(round.opens_at);
    let url = format!("/sales/{}/claims", round.id);

    db::query!(
        "CREATE TEMP TRIGGER reject_claim BEFORE INSERT ON claims
         BEGIN SELECT RAISE(ABORT, 'forced claim insert failure'); END"
    )
    .unprepared()
    .await?;

    app.post(&url)
        .acting_as(&user)
        .header("Accept", "application/json")
        .await
        .assert_status(500);
    let current = SaleRound::find_or_fail(round.id).await?;
    assert_eq!((current.remaining_stock, current.stock_version), (1, 0));
    assert_eq!(Claim::query().count().await?, 0);
    broadcasts.assert_nothing_broadcasted();

    db::query!("DROP TRIGGER reject_claim").unprepared().await?;
    app.post(&url)
        .acting_as(&user)
        .header("Accept", "application/json")
        .await
        .assert_status(201);
    let current = SaleRound::find_or_fail(round.id).await?;
    assert_eq!((current.remaining_stock, current.stock_version), (0, 1));
    assert_eq!(Claim::query().count().await?, 1);
    broadcasts.assert_broadcasted_times::<StockUpdated>(1);
    Ok(())
}

#[laravel::test]
async fn only_new_claims_queue_public_stock_updates(app: Application) -> laravel::Result<()> {
    let broadcasts = broadcast::fake();
    let round = round(2).await?;
    let first = User::factory().create().await?;
    let second = User::factory().create().await?;
    let url = format!("/sales/{}/claims", round.id);
    let _clock = app.travel_to(round.opens_at);

    for (user, status) in [(&first, 201), (&first, 200), (&second, 201)] {
        app.post(&url)
            .acting_as(user)
            .header("Accept", "application/json")
            .await
            .assert_status(status);
    }

    broadcasts.assert_broadcasted_times::<StockUpdated>(2);
    for version in [1, 2] {
        broadcasts.assert_broadcasted_where::<StockUpdated>(|event| {
            event.name == "stock.updated"
                && event.channels == [format!("sales.{}", round.id)]
                && event.queued
                && event.payload
                    == json!({
                        "roundId": round.id.to_string(),
                        "remainingStock": 2 - version,
                        "stockVersion": version,
                    })
        });
    }
    Ok(())
}

async fn round(stock: i64) -> laravel::Result<SaleRound> {
    let opens_at: Timestamp = "2026-12-03T01:00:00Z".parse()?;
    let closes_at: Timestamp = "2026-12-03T01:01:00Z".parse()?;
    create!(SaleRound {
        initial_stock: stock,
        remaining_stock: stock,
        opens_at,
        closes_at,
    })
    .await
}
