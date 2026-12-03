use laravel::config::Section;

pub const DEMO_EMAIL: &str = "portfolio@example.test";

#[derive(Clone, Section)]
pub struct Portfolio {
    #[env("KILAT_PORTFOLIO_ROUND_ID")]
    pub round_id: Option<i64>,
    #[env("KILAT_PORTFOLIO_DEMO_PASSWORD")]
    pub demo_password: Option<String>,
}
