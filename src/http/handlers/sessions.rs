use laravel::auth::Auth;
use laravel::hash::Password;
use laravel::inertia::{self, Page, props};
use laravel::prelude::*;

use crate::models::User;

use super::{sales, welcome};

#[laravel::query]
pub struct SaleReturn {
    #[validate(min_value(1))]
    sale: Option<i64>,
}

#[laravel::input]
#[validate(anyone)]
pub struct SignIn {
    #[transform(lowercase)]
    #[validate(required, email, max_length(254))]
    email: String,
    #[validate(required)]
    password: Password,
}

#[laravel::auth::page(login)]
pub async fn create(Query(destination): Query<SaleReturn>) -> Page {
    inertia::render(
        "Auth/Login",
        props! {
            roundId => destination.sale.map(|id| id.to_string()),
        },
    )
}

pub async fn store(
    auth: Auth<User>,
    Query(destination): Query<SaleReturn>,
    Valid(form): Valid<SignIn>,
) -> laravel::Result<Redirect> {
    auth.attempt(&form.email, &form.password).await?;

    if let Some(id) = destination.sale {
        return Ok(Redirect::intended(sales::show, id));
    }
    Ok(Redirect::intended(welcome::show, ()))
}

pub async fn destroy(auth: Auth<User>) -> laravel::Result<Redirect> {
    auth.logout().await?;
    inertia::clear_history()?;

    Ok(redirect!(welcome::show))
}
