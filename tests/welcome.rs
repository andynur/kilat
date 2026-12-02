use app::models::SaleRound;
use laravel::testing::prelude::*;
use serde_json::Value;

const PORTFOLIO_PASSWORD: &str = "test-public-password";

fn portfolio_app() -> Application {
    app::testing::configure()
        .with_env("KILAT_PORTFOLIO_ROUND_ID", "1")
        .with_env("KILAT_PORTFOLIO_DEMO_PASSWORD", PORTFOLIO_PASSWORD)
        .create()
}

#[laravel::test(app = portfolio_app)]
async fn the_portfolio_account_can_sign_in_but_is_hidden_outside_staging(app: Application) -> laravel::Result<()> {
    app.command("sales:portfolio:provision")
        .await
        .assert_successful()
        .assert_output_missing(PORTFOLIO_PASSWORD);
    let demo = SaleRound::query().first_or_fail().await?;
    assert_eq!(
        demo.id,
        app.config()
            .section::<app::config::portfolio::Portfolio>()
            .round_id
            .unwrap()
    );

    app.get("/")
        .await
        .assert_ok()
        .assert_inertia()
        .component("Landing")
        .equals("demo", Value::Null);

    let login_path = format!("/login?sale={}", demo.id);
    let guest = app.get(&login_path).await;
    app.post(&login_path)
        .with_cookies_from(&guest)
        .header("Sec-Fetch-Site", "none")
        .header("X-CSRF-TOKEN", guest.cookie("XSRF-TOKEN").unwrap())
        .form([("email", "portfolio@example.test"), ("password", PORTFOLIO_PASSWORD)])
        .await
        .assert_redirect_to(format!("/sales/{}", demo.id));
    Ok(())
}
