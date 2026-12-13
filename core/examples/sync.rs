//! Live check: fetch every default source and print per-source results.
use aibrief_core::aggregator::{deduplicate_and_sort, FeedAggregator, FeedSyncEvent};
use aibrief_core::sources::default_sources;
use std::time::{Duration, Instant};

#[tokio::main]
async fn main() {
    let agg = FeedAggregator::new(Duration::from_secs(10));
    let sources = default_sources();
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
    let t0 = Instant::now();
    let run = async { agg.stream_articles(&sources, tx).await };
    let collect = async {
        let mut all = vec![];
        while let Some(ev) = rx.recv().await {
            match ev {
                FeedSyncEvent::SourceCompleted { source_name, articles, .. } => {
                    println!("{:>6.2}s ok   {:<18} {:>3} articles", t0.elapsed().as_secs_f32(), source_name, articles.len());
                    all.extend(articles);
                }
                FeedSyncEvent::SourceFailed { source_name, message, .. } => println!("{:>6.2}s FAIL {source_name}: {message}", t0.elapsed().as_secs_f32()),
                FeedSyncEvent::Finished => break,
                _ => {}
            }
        }
        all
    };
    let (_, all) = tokio::join!(run, collect);
    let merged = deduplicate_and_sort(all);
    println!("merged {} articles in {:.2}s; newest: {}", merged.len(), t0.elapsed().as_secs_f32(), merged[0].title);
}
