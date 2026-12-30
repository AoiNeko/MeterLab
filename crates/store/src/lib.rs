mod archive;
mod workspace;

pub use archive::{ArchiveEntry, ArchiveInfo};
pub use workspace::{Current, Workspace};

use thiserror::Error;

const SCHEMA: &str = include_str!("../../../db/migrations/0001_workspace.sql");
const SEED: &str = include_str!("../../../db/seeds/s01.sql");
const SCHEMA_VERSION: i64 = 1;
const APP_ID: i64 = 0x4D4C4142;

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("数据库操作失败：{0}")]
    Sql(#[from] rusqlite::Error),
    #[error("文件操作失败：{0}")]
    Io(#[from] std::io::Error),
    #[error("压缩包不受支持：{0}")]
    Zip(#[from] zip::result::ZipError),
    #[error("数据格式无效：{0}")]
    Json(#[from] serde_json::Error),
    #[error("版本冲突，请重新加载当前工作区")]
    Conflict,
    #[error("相同请求号不能用于不同内容")]
    Reused,
    #[error("不兼容或损坏：{0}")]
    Invalid(&'static str),
}

pub type Result<T> = std::result::Result<T, StoreError>;
