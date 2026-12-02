use laravel::auth::Auth;
use laravel::inertia::{self, Page, props};

use crate::models::User;

pub async fn show(auth: Auth<User>) -> laravel::Result<Page> {
    Ok(inertia::render(
        "Welcome",
        props! {
            laravelVersion => laravel::VERSION,
            signedIn => auth.user().await?.is_some(),
        },
    ))
}
