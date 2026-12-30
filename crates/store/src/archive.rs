use crate::workspace::{
    activate, check_version, load_current, now_ms, open_live, secure_connection,
};
use crate::{Current, Result, StoreError, Workspace, SCHEMA, SCHEMA_VERSION};
use meter_model::ENGINE_VERSION;
use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::fs::{self, File};
use std::io::{Read, Write};
use std::path::Path;
use tempfile::NamedTempFile;
use zip::{write::SimpleFileOptions, CompressionMethod, ZipArchive, ZipWriter};

const MAX_DB: u64 = 128 * 1024 * 1024;
const MAX_MANIFEST: u64 = 32 * 1024;
const MANIFEST: &str = "manifest.json";
const SQLITE: &str = "workspace.sqlite";

#[derive(Serialize, Debug)]
pub struct ArchiveEntry {
    pub name: String,
    pub bytes: u64,
    pub modified_ms: u64,
}

#[derive(Serialize, Deserialize, Debug, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Manifest {
    pub format: u16,
    pub schema: i64,
    pub engine: String,
    pub created_ms: i64,
    pub revision: i64,
    pub devices: i64,
    pub projects: i64,
    pub assets: i64,
    pub plugins: Vec<String>,
    pub sha256: String,
}

#[derive(Serialize, Debug)]
pub struct ArchiveInfo {
    pub name: String,
    pub manifest: Manifest,
    pub current: Current,
}

fn allowed(name: &str) -> bool {
    name.ends_with(".emsim")
        && (7..=128).contains(&name.len())
        && name
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_'))
}

fn digest(path: &Path) -> Result<String> {
    let mut hash = Sha256::new();
    let mut input = File::open(path)?;
    let mut buffer = [0u8; 65536];
    loop {
        let used = input.read(&mut buffer)?;
        if used == 0 {
            break;
        }
        hash.update(&buffer[..used]);
    }
    Ok(hex::encode(hash.finalize()))
}

fn structure(conn: &Connection) -> Result<String> {
    Ok(conn.query_row(
        "SELECT json_group_array(json_array(type,name,tbl_name,sql) ORDER BY type,name)
        FROM sqlite_schema WHERE substr(name,1,7) <> 'sqlite_'",
        [],
        |row| row.get(0),
    )?)
}

fn verify(conn: &Connection) -> Result<Current> {
    check_version(conn)?;
    let known = Connection::open_in_memory()?;
    known.execute_batch(SCHEMA)?;
    if structure(conn)? != structure(&known)? {
        return Err(StoreError::Invalid("数据库对象不在 v1 白名单内"));
    }
    let integrity: String = conn.query_row("PRAGMA integrity_check(1)", [], |row| row.get(0))?;
    if integrity != "ok" || conn.prepare("PRAGMA foreign_key_check")?.exists([])? {
        return Err(StoreError::Invalid("数据库完整性或外键检查失败"));
    }
    let mut assets = conn.prepare("SELECT sha256,bytes FROM asset")?;
    let mut rows = assets.query([])?;
    while let Some(row) = rows.next()? {
        let bytes = row
            .get_ref(1)?
            .as_blob()
            .map_err(|_| StoreError::Invalid("资源内容非法"))?;
        if hex::encode(Sha256::digest(bytes)) != row.get::<_, String>(0)? {
            return Err(StoreError::Invalid("资源摘要不匹配"));
        }
    }
    load_current(conn)
}

fn manifest(conn: &Connection, path: &Path, revision: i64, created_ms: i64) -> Result<Manifest> {
    let count = |sql| conn.query_row(sql, [], |row| row.get(0));
    let plugins = conn
        .prepare(
            "SELECT plugin_id || '@' || version FROM plugin_package ORDER BY plugin_id,version",
        )?
        .query_map([], |row| row.get::<_, String>(0))?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(Manifest {
        format: 1,
        schema: SCHEMA_VERSION,
        engine: ENGINE_VERSION.into(),
        revision,
        created_ms,
        plugins,
        projects: count("SELECT count(*) FROM project")?,
        devices: count("SELECT count(*) FROM device")?,
        assets: count("SELECT count(*) FROM asset")?,
        sha256: digest(path)?,
    })
}

impl Workspace {
    pub fn archives(&self) -> Result<Vec<ArchiveEntry>> {
        let mut files = vec![];
        for item in fs::read_dir(self.dir.join("backups"))? {
            let item = item?;
            let name = item.file_name().to_string_lossy().to_string();
            if !allowed(&name) || !item.file_type()?.is_file() {
                continue;
            }
            let metadata = item.metadata()?;
            files.push(ArchiveEntry {
                name,
                bytes: metadata.len(),
                modified_ms: metadata
                    .modified()?
                    .duration_since(std::time::UNIX_EPOCH)
                    .unwrap_or_default()
                    .as_millis() as u64,
            });
        }
        files.sort_by_key(|file| std::cmp::Reverse(file.modified_ms));
        Ok(files)
    }

    pub fn export(&self, expected: i64) -> Result<ArchiveInfo> {
        self.check_revision(expected)?;
        let target = self.dir.join("backups");
        let copy = NamedTempFile::new_in(&self.dir)?;
        self.conn
            .backup("main", copy.path(), None::<fn(rusqlite::backup::Progress)>)?;
        if copy.as_file().metadata()?.len() > MAX_DB {
            return Err(StoreError::Invalid("快照超过 128 MiB"));
        }
        let conn = secure_connection(copy.path(), true)?;
        conn.execute_batch("PRAGMA journal_mode=DELETE;")?;
        let current = verify(&conn)?;
        if current.revision != expected {
            return Err(StoreError::Conflict);
        }
        let metadata = manifest(&conn, copy.path(), current.revision, now_ms())?;
        let name = format!("S01-{}-r{}.emsim", metadata.created_ms, metadata.revision);
        let mut staging = NamedTempFile::new_in(&target)?;
        let mut archive = ZipWriter::new(staging.as_file_mut());
        let options = SimpleFileOptions::default().compression_method(CompressionMethod::Stored);
        let body = serde_json::to_vec(&metadata)?;
        if body.len() as u64 > MAX_MANIFEST {
            return Err(StoreError::Invalid("清单过大"));
        }
        archive.start_file(MANIFEST, options)?;
        archive.write_all(&body)?;
        archive.start_file(SQLITE, options)?;
        std::io::copy(&mut File::open(copy.path())?, &mut archive)?;
        archive.finish()?.sync_all()?;
        staging
            .persist_noclobber(target.join(&name))
            .map_err(|error| error.error)?;
        Ok(ArchiveInfo {
            name,
            manifest: metadata,
            current,
        })
    }

    fn stage(&self, name: &str) -> Result<(NamedTempFile, ArchiveInfo)> {
        if !allowed(name) {
            return Err(StoreError::Invalid("备份文件名不合法"));
        }
        let path = self.dir.join("backups").join(name);
        let stat = fs::symlink_metadata(&path)?;
        if !stat.is_file() || stat.len() > MAX_DB + MAX_MANIFEST + 4096 {
            return Err(StoreError::Invalid("文件大小或类型不受支持"));
        }
        let mut archive = ZipArchive::new(File::open(path)?)?;
        if archive.len() != 2 {
            return Err(StoreError::Invalid("应仅有清单与数据库两个文件"));
        }
        let mut copy = NamedTempFile::new_in(&self.dir)?;
        let mut body = Vec::new();
        for index in 0..2 {
            let mut item = archive.by_index(index)?;
            if item.is_symlink()
                || !item.is_file()
                || item.encrypted()
                || item.compression() != CompressionMethod::Stored
            {
                return Err(StoreError::Invalid("不支持链接、加密或压缩条目"));
            }
            let size = item.size();
            let written = if item.name_raw() == MANIFEST.as_bytes()
                && size <= MAX_MANIFEST
                && body.is_empty()
            {
                item.by_ref()
                    .take(MAX_MANIFEST + 1)
                    .read_to_end(&mut body)? as u64
            } else if item.name_raw() == SQLITE.as_bytes()
                && size <= MAX_DB
                && copy.as_file().metadata()?.len() == 0
            {
                std::io::copy(&mut item.by_ref().take(MAX_DB + 1), copy.as_file_mut())?
            } else {
                return Err(StoreError::Invalid("条目名重复、未知或超过大小上限"));
            };
            if written != size || size == 0 {
                return Err(StoreError::Invalid("条目长度异常"));
            }
        }
        let metadata: Manifest = serde_json::from_slice(&body)?;
        if metadata.format != 1
            || metadata.schema != SCHEMA_VERSION
            || metadata.engine != ENGINE_VERSION
        {
            return Err(StoreError::Invalid("不支持的包格式、数据库版本或引擎"));
        }
        if digest(copy.path())? != metadata.sha256 {
            return Err(StoreError::Invalid("数据库摘要不一致"));
        }
        let conn = secure_connection(copy.path(), false)?;
        let current = verify(&conn)?;
        if manifest(&conn, copy.path(), current.revision, metadata.created_ms)? != metadata {
            return Err(StoreError::Invalid("清单与库内容不匹配"));
        }
        drop(conn);
        Ok((
            copy,
            ArchiveInfo {
                name: name.into(),
                manifest: metadata,
                current,
            },
        ))
    }

    pub fn inspect(&self, name: &str) -> Result<ArchiveInfo> {
        Ok(self.stage(name)?.1)
    }

    pub fn restore(
        &mut self,
        request_id: &str,
        expected: i64,
        name: &str,
        hash: &str,
        validate: impl FnOnce(&Current) -> bool,
    ) -> Result<()> {
        self.check_revision(expected)?;
        let (copy, info) = self.stage(name)?;
        if info.manifest.sha256 != hash || !validate(&info.current) {
            return Err(StoreError::Invalid("预检后文件已变化或场景无法复现"));
        }
        let revision = expected
            .max(info.current.revision)
            .checked_add(1)
            .ok_or(StoreError::Invalid("版本超限"))?;
        let basename = format!("restored-{}-{}.sqlite", now_ms(), revision);
        let location = self.dir.join(&basename);
        copy.as_file().sync_all()?;
        copy.persist_noclobber(&location)
            .map_err(|error| error.error)?;
        let mut restored = open_live(&location)?;
        let tx = restored.transaction()?;
        tx.execute(
            "UPDATE workspace SET revision=?1 WHERE singleton=1",
            [revision],
        )?;
        tx.execute(
            "INSERT INTO audit_log(request_id,event,real_utc_ms,revision,detail)
            VALUES(?1,'restore_offline',?2,?3,json_object('source',?4))",
            params![request_id, now_ms(), revision, name],
        )?;
        tx.commit()?;
        load_current(&restored)?;
        self.check_revision(expected)?;
        activate(&self.dir, &basename)?;
        self.conn = restored;
        Ok(())
    }
}
