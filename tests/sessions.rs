use app::models::{Claim, SaleRound, User};
use laravel::model::create;
use laravel::testing::prelude::*;

const PASSWORD: &str = "fixture-password";

#[laravel::test]
async fn provisioned_accounts_rotate_sessions_and_csrf_on_sign_in_and_sign_out(
    app: Application,
) -> laravel::Result<()> {
    app.command("sales:accounts:provision --count=1")
        .expects_password("Choose a demo account password", PASSWORD)
        .await
        .assert_successful();
    let user = User::query()
        .filter(User::email.eq("demo-1@example.test"))
        .first_or_fail()
        .await?;
    let cookie = laravel::config().session.cookie.clone();

    let guest = app.get("/login").await;
    guest.assert_ok().assert_inertia().component("Auth/Login");
    let guest_session = guest.cookie(&cookie).unwrap();
    let guest_token = guest.cookie("XSRF-TOKEN").unwrap();

    let signed_in = app
        .post("/login")
        .with_cookies_from(&guest)
        .header("Sec-Fetch-Site", "none")
        .header("X-CSRF-TOKEN", &guest_token)
        .form([("email", user.email.as_str()), ("password", PASSWORD)])
        .await;
    signed_in.assert_redirect_to("/").assert_authenticated_as(&user);
    let signed_in_session = signed_in.cookie(&cookie).unwrap();
    let signed_in_token = signed_in.cookie("XSRF-TOKEN").unwrap();
    assert_ne!(guest_session, signed_in_session);
    assert_ne!(guest_token, signed_in_token);

    app.get("/login")
        .with_cookies_from(&signed_in)
        .await
        .assert_redirect_to("/");
    app.get("/").with_cookies_from(&guest).await.assert_guest();

    for invalid_token in ["", guest_token.as_str()] {
        app.post("/logout")
            .with_cookies_from(&signed_in)
            .header("Sec-Fetch-Site", "cross-site")
            .header("X-CSRF-TOKEN", invalid_token)
            .header("Accept", "application/json")
            .await
            .assert_status(419);
    }

    let signed_out = app
        .post("/logout")
        .with_cookies_from(&signed_in)
        .header("Sec-Fetch-Site", "none")
        .header("X-CSRF-TOKEN", &signed_in_token)
        .await;
    signed_out.assert_redirect_to("/").assert_guest();
    assert_ne!(signed_in_session, signed_out.cookie(&cookie).unwrap());
    assert_ne!(signed_in_token, signed_out.cookie("XSRF-TOKEN").unwrap());
    app.get("/").with_cookies_from(&signed_in).await.assert_guest();
    Ok(())
}

#[laravel::test]
async fn sign_in_rejects_missing_csrf_and_throttles_failed_credentials_by_ip(app: Application) -> laravel::Result<()> {
    let user = User::factory().create().await?;
    let credentials = json!({ "email": user.email, "password": "incorrect" });
    app.post("/login")
        .header("Sec-Fetch-Site", "cross-site")
        .json(credentials.clone())
        .await
        .assert_status(419);

    let now = laravel::now();
    let _time = app.travel_to(now);
    for _ in 0..5 {
        app.post("/login")
            .json(credentials.clone())
            .await
            .assert_unprocessable()
            .assert_guest();
    }
    app.post("/login")
        .json(json!({ "email": "demo-2@example.test", "password": "incorrect" }))
        .await
        .assert_too_many_requests();
    Ok(())
}

#[laravel::test]
async fn only_the_signed_in_viewers_claim_is_visible_for_the_requested_round(app: Application) -> laravel::Result<()> {
    for _ in 0..2 {
        app.command("sales:round:create").await.assert_successful();
    }
    let mut rounds = SaleRound::all().await?;
    let other_round = rounds.pop().unwrap();
    let round = rounds.pop().unwrap();
    let first_user = User::factory().create().await?;
    let second_user = User::factory().create().await?;
    let first_claim = create!(Claim {
        sale_round_id: round.id,
        user_id: first_user.id
    })
    .await?;
    let second_claim = create!(Claim {
        sale_round_id: round.id,
        user_id: second_user.id
    })
    .await?;
    create!(Claim {
        sale_round_id: other_round.id,
        user_id: first_user.id
    })
    .await?;
    let url = format!("/sales/{}?user_id={}", round.id, second_user.id);

    app.get(&url)
        .await
        .assert_ok()
        .assert_inertia()
        .component("Sales/Show")
        .equals("claimId", json!(null))
        .equals("signedIn", false);

    let first_session = sign_in(&app, &first_user).await;
    let second_session = sign_in(&app, &second_user).await;
    for (session, claim) in [(&first_session, first_claim), (&second_session, second_claim)] {
        let response = app.get(&url).with_cookies_from(session).await;
        response
            .assert_ok()
            .assert_inertia()
            .equals("claimId", claim.id.to_string())
            .equals("signedIn", true)
            .missing("user");
        let cache_control = response.header("Cache-Control").unwrap();
        assert!(cache_control.contains("private") && cache_control.contains("no-store"));
    }

    app.get(format!("/sales/{}", other_round.id))
        .with_cookies_from(&second_session)
        .await
        .assert_ok()
        .assert_inertia()
        .equals("claimId", json!(null));
    Ok(())
}

#[laravel::test]
async fn claim_writes_require_csrf_and_authentication_and_are_throttled_per_account(
    app: Application,
) -> laravel::Result<()> {
    app.command("sales:round:create").await.assert_successful();
    let round = SaleRound::query().first_or_fail().await?;
    let url = format!("/sales/{}/claims", round.id);
    let first_user = User::factory().create().await?;
    let second_user = User::factory().create().await?;

    let first_session = sign_in(&app, &first_user).await;
    let second_session = sign_in(&app, &second_user).await;

    app.post("/logout").json(json!({})).await.assert_unauthorized();
    app.post(&url)
        .json(json!({ "user_id": first_user.id }))
        .await
        .assert_unauthorized();
    app.post(&url)
        .with_cookies_from(&first_session)
        .header("Sec-Fetch-Site", "cross-site")
        .json(json!({}))
        .await
        .assert_status(419);

    let now = laravel::now();
    let _time = app.travel_to(now);
    for _ in 0..10 {
        app.post(&url)
            .with_cookies_from(&first_session)
            .json(json!({}))
            .await
            .assert_status(409)
            .assert_json_path("reason", "scheduled");
    }
    app.post(&url)
        .with_cookies_from(&first_session)
        .json(json!({ "user_id": second_user.id }))
        .await
        .assert_too_many_requests();
    app.post(&url)
        .with_cookies_from(&second_session)
        .json(json!({}))
        .await
        .assert_status(409)
        .assert_json_path("reason", "scheduled");

    assert_eq!(Claim::query().count().await?, 0);
    assert_eq!(
        SaleRound::find_or_fail(round.id).await?.remaining_stock,
        round.remaining_stock
    );
    Ok(())
}

async fn sign_in(app: &Application, user: &User) -> laravel::testing::TestResponse {
    let response = app
        .post("/login")
        .form([("email", user.email.as_str()), ("password", "password")])
        .await;
    response.assert_redirect_to("/").assert_authenticated_as(user);
    response
}
