use laravel::event::Event;

#[derive(Event)]
pub struct ExampleEvent {
    pub id: u64,
}

#[derive(Event)]
#[event(broadcast(name = "stock.updated", public = "sales.{round_id}"))]
pub struct StockUpdated {
    #[event(rename = "roundId")]
    pub round_id: String,
    #[event(rename = "remainingStock")]
    pub remaining_stock: i64,
    #[event(rename = "stockVersion")]
    pub stock_version: i64,
}
