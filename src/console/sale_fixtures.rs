use laravel::config::{Section, app::Environment};
use laravel::console::{Console, command};
use laravel::hash;
use laravel::model::create;
use laravel::time::{Timestamp, ToSpan};
use laravel::{config, db};

use crate::config::portfolio::{DEMO_EMAIL, Portfolio};
use crate::models::{SaleRound, User};

const ROUND_STOCK: i64 = 100;

/// Create a fresh 100-unit, 60-second fixture round in staging or testing.
#[command("sales:round:create")]
async fn create_round(
    /// Opening time with a UTC offset. Defaults to 30 seconds from now.
    #[arg(long)]
    opens_at: Option<Timestamp>,
    console: &mut Console,
) -> laravel::Result<u8> {
    if !allow_fixtures(console) {
        return Ok(1);
    }

    let opens_at = match opens_at {
        Some(opens_at) => opens_at,
        None => laravel::now().timestamp().checked_add(30.seconds())?,
    };
    let closes_at = opens_at.checked_add(60.seconds())?;

    let round = create!(SaleRound {
        initial_stock: ROUND_STOCK,
        remaining_stock: ROUND_STOCK,
        opens_at,
        closes_at,
    })
    .await?;

    console.line(round.id.to_string());
    Ok(0)
}

/// List rounds with their UTC windows, stock, and stock versions.
#[command("sales:round:list")]
async fn list_rounds(console: &mut Console) -> laravel::Result<()> {
    let rounds = SaleRound::query().order_by(SaleRound::id.desc()).get().await?;
    console.table(
        ["ID", "Opens (UTC)", "Closes (UTC)", "Remaining", "Initial", "Version"],
        rounds.iter().map(|round| {
            [
                round.id.to_string(),
                round.opens_at.to_string(),
                round.closes_at.to_string(),
                round.remaining_stock.to_string(),
                round.initial_stock.to_string(),
                round.stock_version.to_string(),
            ]
        }),
    );
    Ok(())
}

/// Ensure the public staging account exists and create a fresh portfolio round.
#[command("sales:portfolio:provision")]
async fn provision_portfolio(portfolio: Section<Portfolio>, console: &mut Console) -> laravel::Result<u8> {
    if !allow_fixtures(console) {
        return Ok(1);
    }

    let Some(password) = portfolio.demo_password.as_deref() else {
        console.error("Set KILAT_PORTFOLIO_DEMO_PASSWORD to a password intended for public use.");
        return Ok(1);
    };
    if password.trim().is_empty() || password.len() > hash::MAX_PASSWORD_BYTES {
        console.error("The public demo password must be nonblank and at most 72 bytes.");
        return Ok(1);
    }

    let user = User::first_or_create(
        User::email.eq(DEMO_EMAIL),
        create!(User {
            name: "Kilat Portfolio Demo",
            password,
            ..
        }),
    )
    .await?;
    if !hash::check(password, &user.password).await {
        console.error("The configured password does not match the existing portfolio account.");
        return Ok(1);
    }

    let opens_at = laravel::now().timestamp();
    let closes_at = opens_at.checked_add((30 * 24).hours())?;
    let round = create!(SaleRound {
        initial_stock: ROUND_STOCK,
        remaining_stock: ROUND_STOCK,
        opens_at,
        closes_at,
    })
    .await?;
    console.line(round.id.to_string());
    Ok(0)
}

/// Provision accounts demo-1@example.test onward in staging or testing.
///
/// Set KILAT_FIXTURE_PASSWORD for unattended runs. Otherwise the command prompts
/// for a password without echoing it.
#[command("sales:accounts:provision")]
async fn provision_accounts(
    /// Number of numbered accounts to ensure. Existing accounts keep their credentials.
    #[arg(long, default_value_t = 200)]
    count: u16,
    console: &mut Console,
) -> laravel::Result<u8> {
    if !allow_fixtures(console) {
        return Ok(1);
    }
    if count == 0 {
        console.error("The account count must be at least one.");
        return Ok(1);
    }

    let password = match std::env::var("KILAT_FIXTURE_PASSWORD") {
        Ok(password) => password,
        Err(std::env::VarError::NotPresent) => {
            console
                .password("Choose a demo account password")
                .required(true)
                .await?
        }
        Err(error) => return Err(error.into()),
    };
    if password.trim().is_empty() || password.len() > 72 {
        console.error("The demo account password must be nonblank and at most 72 bytes.");
        return Ok(1);
    }

    db::transaction(async |_| {
        for number in 1..=count {
            let email = format!("demo-{number}@example.test");
            let name = format!("Demo {number}");
            User::first_or_create(
                User::email.eq(email),
                create!(User {
                    name,
                    password: &password,
                    ..
                }),
            )
            .await?;
        }
        Ok(())
    })
    .await?;

    console.success(format!("{count} numbered demo accounts are available."));
    Ok(0)
}

fn allow_fixtures(console: &mut Console) -> bool {
    if matches!(config().app.env, Environment::Staging | Environment::Testing) {
        return true;
    }
    console.error("Fixture writes require APP_ENV=staging or APP_ENV=testing.");
    false
}
