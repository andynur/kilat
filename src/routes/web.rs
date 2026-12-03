use laravel::auth::{Authenticate, RedirectIfAuthenticated};
use laravel::http::middleware::{CacheHeaders, Throttle};
use laravel::prelude::*;

use crate::http::handlers::{claims, sales, sessions, snapshots, welcome};

pub fn routes(route: &mut Router) {
    route
        .get("/", welcome::show)
        .middleware(CacheHeaders::new().private().no_store());
    route.get("/case-study.html", async || Redirect::to("/#studi-kasus").permanent());
    route.middleware(RedirectIfAuthenticated).group(|route| {
        route
            .get("/login", sessions::create)
            .middleware(CacheHeaders::new().private().no_store());
        route
            .post("/login", sessions::store)
            .middleware(Throttle::per_minute(5).bucket("sign-in"));
    });
    route.post("/logout", sessions::destroy).middleware(Authenticate);

    route
        .get("/sales/{sale}", sales::show)
        .middleware(CacheHeaders::new().private().no_store());
    route
        .get("/sales/{sale}/snapshot", snapshots::show)
        .middleware(CacheHeaders::new().no_store());
    route
        .post("/sales/{sale}/claims", claims::store)
        .middleware(Authenticate)
        .middleware(Throttle::per_minute(10).bucket("claims"));

    route.fallback(async || laravel::abort(404));
}
