use laravel::prelude::*;
use serde_json::json;

use crate::models::SaleRound;

pub async fn show(Params(round_id): Params<i64>) -> laravel::Result<Json<serde_json::Value>> {
    let round = SaleRound::find_or_fail(round_id).await?;

    Ok(Json(json!({
        "roundId": round.id.to_string(),
        "opensAt": round.opens_at,
        "closesAt": round.closes_at,
        "serverTime": laravel::now().timestamp(),
        "remainingStock": round.remaining_stock,
        "stockVersion": round.stock_version,
    })))
}
