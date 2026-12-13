use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};

use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};

use crate::models::{NewsArticle, NewsSource};
use crate::sources::default_sources;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BookmarkSnapshot {
    #[serde(rename = "bookmarkedIDs")]
    pub bookmarked_ids: BTreeSet<String>,
    pub saved_articles: BTreeMap<String, NewsArticle>,
}

/// JSON files under `~/Library/Application Support/AIBrief/`, same names and shapes as the Swift app.
pub struct LocalStore {
    base: PathBuf,
}

impl LocalStore {
    pub fn new(base: Option<PathBuf>) -> Self {
        let base = base.unwrap_or_else(|| {
            let support = dirs::data_dir().unwrap_or_else(std::env::temp_dir);
            let new_dir = support.join("AIBrief");
            let legacy = support.join("AnimaNews");
            if !new_dir.exists() && legacy.exists() {
                let _ = copy_dir(&legacy, &new_dir);
            }
            new_dir
        });
        LocalStore { base }
    }

    pub fn load_cached_articles(&self) -> Vec<NewsArticle> {
        self.read("articles_cache.json").unwrap_or_default()
    }

    pub fn save_cached_articles(&self, articles: &[NewsArticle]) {
        self.write("articles_cache.json", &articles[..articles.len().min(400)]);
    }

    pub fn load_bookmarks(&self) -> BookmarkSnapshot {
        self.read("bookmarks.json").unwrap_or_default()
    }

    pub fn save_bookmarks(&self, snapshot: &BookmarkSnapshot) {
        self.write("bookmarks.json", snapshot);
    }

    pub fn load_read_ids(&self) -> HashSet<String> {
        self.read::<Vec<String>>("read_ids.json").unwrap_or_default().into_iter().collect()
    }

    pub fn save_read_ids(&self, ids: &HashSet<String>) {
        let sorted: BTreeSet<&String> = ids.iter().collect();
        self.write("read_ids.json", &sorted);
    }

    /// Built-ins always win on metadata; the user's enabled flag and custom feeds are kept.
    pub fn load_sources(&self) -> Vec<NewsSource> {
        let defaults = default_sources();
        let stored: Vec<NewsSource> = match self.read::<Vec<NewsSource>>("sources.json") {
            Some(s) if !s.is_empty() => s,
            _ => return defaults,
        };
        let saved_enabled: HashMap<&str, bool> =
            stored.iter().map(|s| (s.id.as_str(), s.is_enabled)).collect();
        let default_ids: HashSet<String> = defaults.iter().map(|s| s.id.clone()).collect();
        let mut merged: Vec<NewsSource> = defaults
            .into_iter()
            .map(|mut d| {
                if let Some(&on) = saved_enabled.get(d.id.as_str()) {
                    d.is_enabled = on;
                }
                d
            })
            .collect();
        let mut seen = HashSet::new();
        merged.extend(
            stored
                .into_iter()
                .filter(|s| (s.is_custom || !default_ids.contains(&s.id)) && seen.insert(s.id.clone())),
        );
        merged
    }

    pub fn save_sources(&self, sources: &[NewsSource]) {
        self.write("sources.json", sources);
    }

    fn read<T: DeserializeOwned>(&self, name: &str) -> Option<T> {
        let path = self.base.join(name);
        let data = fs::read(&path).ok()?;
        match serde_json::from_slice(&data) {
            Ok(v) => Some(v),
            Err(e) => {
                eprintln!("Corrupt or incompatible {name}; backing up: {e}");
                // Move aside so the next save can't overwrite the user's data.
                let mut backup = path.clone().into_os_string();
                backup.push(".corrupt");
                let _ = fs::remove_file(&backup);
                let _ = fs::rename(&path, &backup);
                None
            }
        }
    }

    fn write<T: Serialize + ?Sized>(&self, name: &str, value: &T) {
        let result = (|| -> std::io::Result<()> {
            fs::create_dir_all(&self.base)?;
            let tmp = self.base.join(format!("{name}.tmp"));
            fs::write(&tmp, serde_json::to_vec_pretty(value)?)?;
            fs::rename(tmp, self.base.join(name)) // atomic replace
        })();
        if let Err(e) = result {
            eprintln!("Failed writing {name}: {e}");
        }
    }
}

fn copy_dir(from: &Path, to: &Path) -> std::io::Result<()> {
    fs::create_dir_all(to)?;
    for entry in fs::read_dir(from)? {
        let entry = entry?;
        let dest = to.join(entry.file_name());
        if entry.file_type()?.is_dir() {
            copy_dir(&entry.path(), &dest)?;
        } else {
            fs::copy(entry.path(), dest)?;
        }
    }
    Ok(())
}
