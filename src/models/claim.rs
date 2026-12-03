use laravel::model::{BelongsTo, model};
use laravel::time::Timestamp;

use super::{SaleRound, User};

#[model]
pub struct Claim {
    pub id: i64,
    pub sale_round_id: i64,
    pub user_id: i64,
    pub created_at: Timestamp,
    pub updated_at: Timestamp,
    #[belongs_to]
    pub sale_round: BelongsTo<SaleRound>,
    #[belongs_to]
    pub user: BelongsTo<User>,
}
