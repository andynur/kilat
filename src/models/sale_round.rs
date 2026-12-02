use laravel::model::model;
use laravel::time::Timestamp;

#[model]
pub struct SaleRound {
    pub id: i64,
    pub initial_stock: i64,
    pub remaining_stock: i64,
    #[default]
    pub stock_version: i64,
    pub opens_at: Timestamp,
    pub closes_at: Timestamp,
    pub created_at: Timestamp,
    pub updated_at: Timestamp,
}
