//! UniFFI surface for the Android app. Mirrors the Tauri commands in desktop/app/src-tauri/src/lib.rs;
//! results and events are JSON strings shaped like desktop/app/src/lib/types.ts.
use std::fmt;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use aibrief_core::aggregator::FeedAggregator;
use aibrief_core::enrich::MetadataEnricher;
use aibrief_core::models::NewsCategory;
use aibrief_core::reader::ReaderContentExtractor;
use aibrief_core::store::LocalStore;
use serde::Serialize;

mod state;
pub use state::MAX_STORED_READ_IDS;
use state::App;

uniffi::setup_scaffolding!();

// flat_error: Kotlin gets Failed(message) via Display; a `message` field would clash with Throwable.message.
#[derive(Debug, uniffi::Error)]
#[uniffi(flat_error)]
pub enum BridgeError {
    Failed { message: String },
}

impl fmt::Display for BridgeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let BridgeError::Failed { message } = self;
        f.write_str(message)
    }
}

impl std::error::Error for BridgeError {}

impl From<String> for BridgeError {
    fn from(message: String) -> Self {
        BridgeError::Failed { message }
    }
}

/// Receives what the desktop backend emits as the `articles` and `sync` events.
#[uniffi::export(callback_interface)]
pub trait SyncListener: Send + Sync {
    /// JSON array of NewsArticle.
    fn on_articles(&self, json: String);
    /// JSON SyncStatus.
    fn on_sync(&self, json: String);
}

fn json<T: Serialize + ?Sized>(v: &T) -> Result<String, BridgeError> {
    serde_json::to_string(v).map_err(|e| e.to_string().into())
}

#[derive(uniffi::Object)]
pub struct Bridge {
    app: Arc<App>,
    rt: Option<tokio::runtime::Runtime>, // Option only so Drop can shut it down without blocking
}

impl Drop for Bridge {
    fn drop(&mut self) {
        if let Some(rt) = self.rt.take() {
            rt.shutdown_background();
        }
    }
}

impl Bridge {
    /// Runs `fut` on the bridge's own tokio runtime (reqwest needs one); the caller's executor just awaits.
    async fn run<T: Send + 'static>(&self, fut: impl std::future::Future<Output = T> + Send + 'static) -> Result<T, BridgeError> {
        let rt = self.rt.as_ref().expect("runtime lives until drop");
        rt.spawn(fut).await.map_err(|e| e.to_string().into())
    }
}

#[uniffi::export]
impl Bridge {
    /// `data_dir`: the app's files dir; same JSON files as the desktop data folder.
    #[uniffi::constructor]
    pub fn new(data_dir: String) -> Result<Arc<Self>, BridgeError> {
        let rt = tokio::runtime::Builder::new_multi_thread().enable_all().build().map_err(|e| e.to_string())?;
        let app = Arc::new(App {
            store: LocalStore::new(Some(PathBuf::from(data_dir))),
            agg: FeedAggregator::new(Duration::from_secs(10)),
            enricher: MetadataEnricher::new(Duration::from_secs(5)),
            reader: ReaderContentExtractor::new(Duration::from_secs(10)),
            data: Mutex::default(),
            refresh: Mutex::default(),
            listener: Mutex::default(),
            rt: rt.handle().clone(),
        });
        Ok(Arc::new(Bridge { app, rt: Some(rt) }))
    }

    pub fn set_listener(&self, listener: Box<dyn SyncListener>) {
        *self.app.listener.lock().unwrap() = Some(Arc::from(listener));
    }

    /// Snapshot JSON. First call loads the store and starts a refresh.
    pub async fn bootstrap(&self) -> Result<String, BridgeError> {
        json(&state::bootstrap(&self.app))
    }

    pub fn refresh(&self) {
        state::start_refresh(&self.app);
    }

    /// ReaderDocument JSON.
    pub async fn load_document(&self, article_id: String) -> Result<String, BridgeError> {
        json(&self.run(state::load_document(self.app.clone(), article_id)).await??)
    }

    /// JSON array of the stored read ids.
    pub fn set_read(&self, ids: Vec<String>, is_read: bool) -> Result<String, BridgeError> {
        json(&state::set_read(&self.app, ids, is_read))
    }

    /// BookmarkSnapshot JSON.
    pub fn toggle_bookmark(&self, article_id: String) -> Result<String, BridgeError> {
        json(&state::toggle_bookmark(&self.app, article_id)?)
    }

    /// JSON array of NewsSource.
    pub fn set_source_enabled(&self, source_id: String, enabled: bool) -> Result<String, BridgeError> {
        json(&state::set_source_enabled(&self.app, source_id, enabled))
    }

    /// `category` is a NewsCategory string (`industry`, `research`, ...). JSON array of NewsSource.
    pub async fn add_custom_source(&self, url: String, category: String) -> Result<String, BridgeError> {
        let category: NewsCategory =
            serde_json::from_value(serde_json::Value::String(category)).map_err(|e| e.to_string())?;
        json(&self.run(state::add_custom_source(self.app.clone(), url, category)).await??)
    }

    /// JSON array of NewsSource.
    pub fn remove_custom_source(&self, source_id: String) -> Result<String, BridgeError> {
        json(&state::remove_custom_source(&self.app, source_id))
    }
}

/// Called once from `dev.aibrief.TlsInit.init(context)` before any network use; without it
/// rustls-platform-verifier panics on the first HTTPS request.
#[cfg(target_os = "android")]
#[no_mangle]
pub extern "system" fn Java_dev_aibrief_TlsInit_init<'l>(
    mut env: jni::EnvUnowned<'l>,
    _class: jni::objects::JClass<'l>,
    context: jni::objects::JObject<'l>,
) {
    env.with_env(|env| rustls_platform_verifier::android::init_with_env(env, context))
        .resolve::<jni::errors::ThrowRuntimeExAndDefault>();
}
