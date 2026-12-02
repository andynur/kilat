use laravel::auth::Auth;
use laravel::inertia::{self, Page, props};
use laravel::prelude::*;

use crate::models::{Claim, SaleRound, User};

pub async fn show(Params(round_id): Params<i64>, auth: Auth<User>) -> laravel::Result<Page> {
    let round = SaleRound::find_or_fail(round_id).await?;
    let viewer = auth.user().await?;
    let claim_id = if let Some(user) = &viewer {
        Claim::query()
            .filter(Claim::sale_round_id.eq(round.id))
            .filter(Claim::user_id.eq(user.id))
            .first()
            .await?
            .map(|claim| claim.id.to_string())
    } else {
        None
    };

    Ok(inertia::render(
        "Sales/Show",
        props! {
            roundId => round.id.to_string(),
            opensAt => round.opens_at,
            closesAt => round.closes_at,
            serverTime => laravel::now().timestamp(),
            initialStock => round.initial_stock,
            remainingStock => round.remaining_stock,
            stockVersion => round.stock_version,
            signedIn => viewer.is_some(),
            claimId => claim_id,
        },
    )
    .encrypt_history(true))
}
