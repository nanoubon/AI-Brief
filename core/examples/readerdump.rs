//! Prints extractor output for saved pages (dir with NAME.html + NAME.url) for diffing against Swift.
use aibrief_core::{models::ReaderBlock, reader::extract};
use url::Url;
fn pre(s: &str) -> String { s.chars().take(50).collect() }
fn main() {
    let dir = std::env::args().nth(1).unwrap();
    let mut names: Vec<String> = std::fs::read_dir(&dir).unwrap().filter_map(|e| e.ok()?.file_name().to_str()?.strip_suffix(".html").map(String::from)).collect();
    names.sort();
    for n in names {
        let html = String::from_utf8_lossy(&std::fs::read(format!("{dir}/{n}.html")).unwrap()).into_owned();
        let url = Url::parse(std::fs::read_to_string(format!("{dir}/{n}.url")).unwrap().trim()).unwrap();
        let d = extract(&html, &url, None);
        println!("## {n} ok={} blocks={} words={} title={} hero={}", d.extraction_succeeded, d.blocks.len(), d.word_count, d.title, d.hero_image_url.map_or("nil".into(), |u| u.to_string()));
        for b in &d.blocks {
            match b {
                ReaderBlock::Heading { level, text, .. } => println!("h{level}\t{}", pre(text)),
                ReaderBlock::Paragraph { text, .. } => println!("p\t{}", pre(text)),
                ReaderBlock::Quote { text, .. } => println!("quote\t{}", pre(text)),
                ReaderBlock::Code { text, .. } => println!("code\t{}", pre(text)),
                ReaderBlock::BulletList { items, .. } => println!("list\t{}", items.len()),
                ReaderBlock::Image { url, .. } => println!("img\t{}", pre(url.as_str())),
            }
        }
    }
}
