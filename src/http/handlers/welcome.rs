use laravel::auth::Auth;
use laravel::config::Section;
use laravel::config::app::Environment;
use laravel::inertia::{self, Page, props};
use serde_json::json;

use crate::config::portfolio::{DEMO_EMAIL, Portfolio};
use crate::models::{SaleRound, User};

pub async fn show(auth: Auth<User>, portfolio: Section<Portfolio>) -> laravel::Result<Page> {
    let demo = match (&laravel::config().app.env, portfolio.round_id, &portfolio.demo_password) {
        (Environment::Staging, Some(round_id), Some(password)) if !password.trim().is_empty() => {
            SaleRound::find(round_id)
                .await?
                .map(|round| json!({ "roundId": round.id.to_string(), "email": DEMO_EMAIL, "password": password }))
        }
        _ => None,
    };

    Ok(inertia::render(
        "Landing",
        props! {
            laravelVersion => laravel::VERSION,
            signedIn => auth.user().await?.is_some(),
            demo => demo,
        },
    ))
}
