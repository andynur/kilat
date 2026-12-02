use laravel::auth::Authenticated;
use laravel::db::{self, Backend};
use laravel::model::create;
use laravel::prelude::*;
use serde_json::json;

use crate::events::StockUpdated;
use crate::models::{Claim, SaleRound, User};

pub async fn store(
    Params(round_id): Params<i64>,
    Authenticated(user): Authenticated<User>,
) -> laravel::Result<Response> {
    Ok(claim(round_id, user.id)
        .await?
        .with_header("Cache-Control", "private, no-store"))
}

pub(crate) fn respond(response: Response, error: &laravel::Error, request: &Request) -> Response {
    if !request.route_is(store) {
        return response;
    }

    // Session and throttle storage can encounter the same SQLite lock as the claim transaction.
    let response = if db::sqlx::Sqlite::retryable(error) {
        (StatusCode::SERVICE_UNAVAILABLE, Json(json!({ "reason": "contention" }))).into_response()
    } else {
        response
    };
    response.with_header("Cache-Control", "private, no-store")
}

async fn claim(round_id: i64, user_id: i64) -> laravel::Result<(StatusCode, Json<serde_json::Value>)> {
    if let Some(claim) = existing_claim(round_id, user_id).await? {
        return Ok(confirmation(StatusCode::OK, claim.id));
    }

    let result = db::transaction_with_attempts(3, async |tx| {
        // Take SQLite's writer lock before reading the clock or opening a read snapshot.
        db::query!(
            tx,
            "UPDATE sale_rounds SET remaining_stock = remaining_stock WHERE 1 = 0"
        )
        .update()
        .await?;

        if let Some(claim) = existing_claim(round_id, user_id).await? {
            return Ok(confirmation(StatusCode::OK, claim.id));
        }

        let now = laravel::now().timestamp();
        let updated = db::query!(
            tx,
            "UPDATE sale_rounds
             SET remaining_stock = remaining_stock - 1, stock_version = stock_version + 1, updated_at = {now}
             WHERE id = {round_id} AND remaining_stock > 0 AND opens_at <= {now} AND closes_at > {now}"
        )
        .update()
        .await?;

        if updated == 0 {
            let round = SaleRound::find_or_fail(round_id).await?;
            let reason = if now < round.opens_at {
                "scheduled"
            } else if now >= round.closes_at {
                "ended"
            } else {
                "sold_out"
            };
            return Ok((StatusCode::CONFLICT, Json(json!({ "reason": reason }))));
        }

        let claim = create!(Claim {
            sale_round_id: round_id,
            user_id
        })
        .await?;
        let round = SaleRound::find_or_fail(round_id).await?;
        let event = StockUpdated {
            round_id: round_id.to_string(),
            remaining_stock: round.remaining_stock,
            stock_version: round.stock_version,
        };
        db::after_commit(async move || {
            if let Err(error) = event.dispatch().await {
                tracing::error!(
                    round_id,
                    stock_version = round.stock_version,
                    %error,
                    "Could not enqueue committed stock update; check the broadcast queue"
                );
            }
            Ok(())
        })
        .await?;

        Ok(confirmation(StatusCode::CREATED, claim.id))
    })
    .await;

    match result {
        Err(error) if db::is_unique_violation(&error) => {
            if let Some(claim) = existing_claim(round_id, user_id).await? {
                return Ok(confirmation(StatusCode::OK, claim.id));
            }
            Err(error)
        }
        result => result,
    }
}

async fn existing_claim(round_id: i64, user_id: i64) -> laravel::Result<Option<Claim>> {
    Claim::query()
        .filter(Claim::sale_round_id.eq(round_id))
        .filter(Claim::user_id.eq(user_id))
        .first()
        .await
}

fn confirmation(status: StatusCode, claim_id: i64) -> (StatusCode, Json<serde_json::Value>) {
    (status, Json(json!({ "claimId": claim_id.to_string() })))
}
