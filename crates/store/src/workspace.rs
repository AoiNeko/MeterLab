use crate::{Result, StoreError, APP_ID, SCHEMA, SCHEMA_VERSION, SEED};
use meter_model::{Plan, Snapshot, ENGINE_VERSION};
use rusqlite::{params, Connection, OpenFlags, OptionalExtension, TransactionBehavior};
use serde::Serialize;
use serde_json::{json, Value};
use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

pub struct Workspace {
    pub(crate) dir: PathBuf,
    pub(crate) conn: Connection,
    _lease: File,
}

#[derive(Clone, Debug, Serialize)]
pub struct Current {
    pub revision: i64,
    pub run_id: i64,
    pub snapshot: Snapshot,
    pub pending: Value,
}

pub(crate) fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as i64
}

pub(crate) fn secure_connection(path: &Path, write: bool) -> Result<Connection> {
    let access = if write {
        OpenFlags::SQLITE_OPEN_READ_WRITE
    } else {
        OpenFlags::SQLITE_OPEN_READ_ONLY
    };
    let conn = Connection::open_with_flags(path, access | OpenFlags::SQLITE_OPEN_NOFOLLOW)?;
    conn.busy_timeout(Duration::from_secs(2))?;
    conn.execute_batch(
        "PRAGMA trusted_schema=OFF; PRAGMA foreign_keys=ON; PRAGMA recursive_triggers=ON;",
    )?;
    if !write {
        conn.execute_batch("PRAGMA query_only=ON;")?;
    }
    Ok(conn)
}

pub(crate) fn check_version(conn: &Connection) -> Result<()> {
    let pragma = |name| conn.pragma_query_value(None, name, |row| row.get::<_, i64>(0));
    if pragma("application_id")? != APP_ID || pragma("user_version")? != SCHEMA_VERSION {
        return Err(StoreError::Invalid("数据库标识或版本不受支持"));
    }
    Ok(())
}

pub(crate) fn activate(dir: &Path, basename: &str) -> Result<()> {
    let mut pointer = tempfile::NamedTempFile::new_in(dir)?;
    pointer.write_all(basename.as_bytes())?;
    pointer.as_file().sync_all()?;
    pointer
        .persist(dir.join("ACTIVE"))
        .map_err(|error| error.error)?;
    Ok(())
}

pub(crate) fn open_live(path: &Path) -> Result<Connection> {
    let conn = secure_connection(path, true)?;
    check_version(&conn)?;
    conn.execute_batch("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL;")?;
    Ok(conn)
}

pub(crate) fn load_current(conn: &Connection) -> Result<Current> {
    let (revision, run_id, version, state, pending, at_ms, compiled, seq): (
        i64,
        i64,
        String,
        String,
        String,
        i64,
        String,
        i64,
    ) = conn.query_row(
        "SELECT w.revision,r.id,r.engine_version,c.state,c.pending,c.at_ms,r.compiled,c.seq
            FROM workspace w CROSS JOIN run r JOIN checkpoint c ON r.id=c.run_id
            WHERE r.active=1 AND r.project_id='home' AND r.scenario_id='S-01' ORDER BY c.seq DESC LIMIT 1",
        [],
        |row| {
            Ok((
                row.get(0)?,
                row.get(1)?,
                row.get(2)?,
                row.get(3)?,
                row.get(4)?,
                row.get(5)?,
                row.get(6)?,
                row.get(7)?,
            ))
        },
    )?;
    let snapshot: Snapshot = serde_json::from_str(&state)?;
    snapshot
        .cursor
        .validate()
        .map_err(|_| StoreError::Invalid("检查点参数非法"))?;
    let plan: Value = serde_json::from_str(&compiled)?;
    let expected_plan = serde_json::to_value(snapshot.cursor.plan)?;
    if version != ENGINE_VERSION
        || plan["engine"] != ENGINE_VERSION
        || plan["seed"] != 20260115
        || plan["plan"] != expected_plan
        || seq > revision
        || at_ms != i64::from(snapshot.cursor.elapsed_s) * 1000
    {
        return Err(StoreError::Invalid("引擎、计划或仿真时刻不匹配"));
    }
    let input: String = conn.query_row(
        "SELECT payload FROM input_event WHERE run_id=?1 AND seq=?2 AND command='save' AND at_ms=?3",
        params![run_id,seq,at_ms], |row| row.get(0))?;
    if serde_json::from_str::<Value>(&input)? != serde_json::to_value(snapshot.cursor)? {
        return Err(StoreError::Invalid("输入事件与检查点不一致"));
    }
    let mut members = conn.prepare(
        "SELECT r.device_id,r.spec_id,rule.parameters FROM run_member r
            JOIN rule_revision rule ON r.project_id=rule.project_id AND r.rule_id=rule.id
            JOIN device d ON d.project_id=r.project_id AND d.id=r.device_id AND d.spec_id=r.spec_id
            JOIN spec_revision spec ON r.spec_id=spec.id AND spec.state='published'
            WHERE r.run_id=?1 AND rule.algorithm=?2",
    )?;
    let mut rows = members.query(params![run_id, ENGINE_VERSION])?;
    let mut seen = 0;
    while let Some(row) = rows.next()? {
        let id: String = row.get(0)?;
        let spec: String = row.get(1)?;
        let parameters: String = row.get(2)?;
        if matches!(
            (id.as_str(), spec.as_str()),
            ("EM-01", "E1@1")
                | ("WM-01", "W1@1")
                | ("GM-01", "G1@1")
                | ("HM-01", "H1@1")
                | ("SW-01", "SW2@1")
                | ("GW-01", "GW1@1")
        ) && serde_json::from_str::<Value>(&parameters)? == expected_plan
        {
            seen += 1;
        }
    }
    if seen != 6 {
        return Err(StoreError::Invalid("S-01 缺少匹配的设备、规格或运行规则"));
    }
    for (device, key, expected) in snapshot.points() {
        let reading: (i64,i64) = conn.query_row(
            "SELECT raw,remainder FROM live_point WHERE run_id=?1 AND device_id=?2 AND point_key=?3 AND seq=?4 AND quality='ok'",
            params![run_id,device,key,seq], |row| Ok((row.get(0)?,row.get(1)?)))?;
        if reading != (expected.raw, expected.remainder) {
            return Err(StoreError::Invalid("当前值与检查点不一致"));
        }
    }
    Ok(Current {
        revision,
        run_id,
        snapshot,
        pending: serde_json::from_str(&pending)?,
    })
}

impl Workspace {
    pub fn open(dir: &Path, initial: &Snapshot, pending: &Value) -> Result<Self> {
        if !dir.is_absolute() {
            return Err(StoreError::Invalid("工作区需要绝对路径"));
        }
        fs::create_dir_all(dir.join("backups"))?;
        let canonical = fs::canonicalize(dir)?;
        let dir = canonical.as_path();
        if !fs::symlink_metadata(dir.join("backups"))?.is_dir() {
            return Err(StoreError::Invalid("备份目录不能是链接"));
        }
        let lease = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(dir.join("LOCK"))?;
        lease
            .try_lock()
            .map_err(|_| StoreError::Invalid("工作区已被其他进程占用"))?;
        let pointer = dir.join("ACTIVE");
        let (basename, new_store) = match fs::read_to_string(&pointer) {
            Ok(name) => (name, false),
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                ("workspace.sqlite".into(), true)
            }
            Err(error) => return Err(error.into()),
        };
        if !basename.ends_with(".sqlite")
            || !basename
                .bytes()
                .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_'))
        {
            return Err(StoreError::Invalid("工作区指针错误"));
        }
        let path = dir.join(&basename);
        if new_store && !path.exists() {
            let staging = tempfile::NamedTempFile::new_in(dir)?;
            let conn = secure_connection(staging.path(), true)?;
            conn.execute_batch(SCHEMA)?;
            conn.execute_batch(SEED)?;
            drop(conn);
            staging
                .persist_noclobber(&path)
                .map_err(|error| error.error)?;
        }
        let mut workspace = Self {
            dir: dir.into(),
            conn: open_live(&path)?,
            _lease: lease,
        };
        if new_store {
            let empty: bool = workspace.conn.query_row(
                "SELECT revision=0 AND NOT EXISTS(SELECT 1 FROM run) FROM workspace WHERE singleton=1",
                [], |row| row.get(0))?;
            if empty {
                workspace.save("init-s01", 0, initial, pending)?;
            }
            load_current(&workspace.conn)?;
            activate(dir, &basename)?;
        }
        load_current(&workspace.conn)?;
        Ok(workspace)
    }

    pub fn current(&self) -> Result<Current> {
        load_current(&self.conn)
    }

    pub fn check_revision(&self, expected: i64) -> Result<()> {
        let actual: i64 = self.conn.query_row(
            "SELECT revision FROM workspace WHERE singleton=1",
            [],
            |row| row.get(0),
        )?;
        if actual != expected {
            return Err(StoreError::Conflict);
        }
        Ok(())
    }

    pub fn catalog(&self) -> Result<Value> {
        let group = |sql: &str| -> Result<Value> {
            let result: String = self.conn.query_row(sql, [], |row| row.get(0))?;
            Ok(serde_json::from_str(&result)?)
        };
        let specs = group("SELECT json_group_array(json_object(
            'id',spec.id, 'model',model.id, 'vendor',model.vendor, 'hardware',model.hardware,
            'firmware',spec.firmware_version, 'kind',kind.code, 'label',kind.label,
            'ratings',json(spec.ratings), 'provider',kind.provider,
            'points',json((SELECT json_group_array(json_object('key',key,'label',label,'unit',unit,'access',access,'kind',kind) ORDER BY rowid)
                      FROM point_def WHERE spec_id=spec.id)),
            'photos',(SELECT count(*) FROM spec_asset WHERE spec_id=spec.id AND kind!='thumbnail')
        ) ORDER BY spec.rowid) FROM spec_revision spec JOIN model ON model.id=spec.model_id
            JOIN device_kind kind ON kind.code=model.kind WHERE spec.state='published'")?;
        let devices = group("SELECT json_group_array(json_object('id',id,'serial',serial,'name',label,'spec',spec_id) ORDER BY rowid)
            FROM device WHERE project_id='home'")?;
        let mappings = group("SELECT json_group_array(json_object(
            'id',mapping.id,'plugin',mapping.plugin_id,'version',mapping.version,'profile',mapping.profile,
            'runtime',plugin.runtime,'locator',entry.locator,'point',entry.point_key,'parameters',json(entry.parameters),
            'resource',endpoint.resource_key,'address',binding.address,'manifest',json(plugin.manifest)
        ) ORDER BY mapping.rowid)
        FROM mapping_revision mapping JOIN mapping_entry entry ON mapping.id=entry.mapping_id
        JOIN plugin_package plugin ON plugin.plugin_id=mapping.plugin_id AND plugin.version=mapping.version
        LEFT JOIN binding ON binding.mapping_id=mapping.id AND binding.project_id='home' AND binding.enabled=1
        LEFT JOIN endpoint ON endpoint.id=binding.endpoint_id AND endpoint.project_id=binding.project_id")?;
        let links = group("SELECT json_group_array(json_object('plane',plane,'parent',parent_id,'child',child_id,'port',port))
            FROM topology_edge WHERE project_id='home'")?;
        Ok(
            json!({"specs":specs,"devices":devices,"mappings":mappings,"links":links,
            "backup_dir":self.dir.join("backups"),"sqlite":rusqlite::version(),"schema":SCHEMA_VERSION}),
        )
    }

    pub fn probe_binding(&self, plugin_id: &str) -> Result<Value> {
        let result: Option<String> = self.conn.query_row(
            "SELECT json_object('profile',binding.profile,'role',binding.role,'address',CAST(binding.address AS INTEGER),
                'point',entry.point_key,'parameters',json(entry.parameters))
             FROM binding JOIN mapping_revision mapping ON mapping.id=binding.mapping_id
             JOIN mapping_entry entry ON entry.mapping_id=mapping.id
             WHERE binding.project_id='home' AND binding.enabled=1 AND binding.device_id='EM-01'
             AND mapping.plugin_id=?1 AND mapping.state='published' AND mapping.version='1.0.0' AND entry.point_key='energy.import'",
            [plugin_id], |row| row.get(0)).optional()?;
        Ok(serde_json::from_str(&result.ok_or(
            StoreError::Invalid("协议未绑定或缺少必要的厂商参数"),
        )?)?)
    }

    pub fn save(
        &mut self,
        request_id: &str,
        expected: i64,
        snapshot: &Snapshot,
        pending: &Value,
    ) -> Result<()> {
        snapshot
            .cursor
            .validate()
            .map_err(|_| StoreError::Invalid("场景参数非法"))?;
        let cursor = snapshot.cursor;
        let payload = serde_json::to_string(&cursor)?;
        let state = serde_json::to_string(snapshot)?;
        let pending_json = serde_json::to_string(pending)?;
        let transaction = self
            .conn
            .transaction_with_behavior(TransactionBehavior::Immediate)?;
        let existing: Option<String> = transaction
            .query_row(
                "SELECT payload FROM input_event WHERE request_id=?1",
                [request_id],
                |row| row.get(0),
            )
            .optional()?;
        if let Some(saved) = existing {
            return if saved == payload {
                Ok(())
            } else {
                Err(StoreError::Reused)
            };
        }
        let changed = transaction.execute(
            "UPDATE workspace SET revision=revision+1 WHERE singleton=1 AND revision=?1",
            [expected],
        )?;
        if changed != 1 {
            return Err(StoreError::Conflict);
        }
        let revision = expected
            .checked_add(1)
            .ok_or(StoreError::Invalid("版本超限"))?;
        let at_ms = i64::from(cursor.elapsed_s) * 1000;
        let current: Option<(i64,String,i64)> = transaction.query_row(
            "SELECT r.id,r.compiled,c.at_ms FROM run r JOIN checkpoint c ON r.id=c.run_id WHERE active=1 ORDER BY c.seq DESC LIMIT 1",
            [],|row| Ok((row.get(0)?,row.get(1)?,row.get(2)?))).optional()?;
        let compiled =
            json!({"engine":ENGINE_VERSION,"plan":cursor.plan,"seed":20260115}).to_string();
        let run_id = match current {
            Some((run, config, previous)) if config == compiled && at_ms >= previous => run,
            _ => {
                transaction.execute("UPDATE run SET active=0 WHERE active=1", [])?;
                transaction.execute(
                    "INSERT INTO run(project_id,scenario_id,engine_version,started_utc_ms,compiled)
                    VALUES('home','S-01',?1,?2,?3)",
                    params![ENGINE_VERSION, now_ms(), compiled],
                )?;
                let run = transaction.last_insert_rowid();
                let rule = if cursor.plan == Plan::default() {
                    "morning@1".to_string()
                } else {
                    let id = format!("morning-run@{run}");
                    transaction.execute(
                        "INSERT INTO rule_revision(project_id,id,algorithm,parameters) VALUES('home',?1,?2,?3)",
                        params![id,ENGINE_VERSION,serde_json::to_string(&cursor.plan)?],
                    )?;
                    id
                };
                transaction.execute(
                    "INSERT INTO run_member(run_id,project_id,device_id,spec_id,rule_id)
                    SELECT ?1,s.project_id,s.device_id,d.spec_id,?2 FROM scenario_member s
                    JOIN device d ON s.project_id=d.project_id AND s.device_id=d.id
                    WHERE s.project_id='home' AND s.scenario_id='S-01'",
                    params![run, rule],
                )?;
                run
            }
        };
        transaction.execute(
            "INSERT INTO input_event VALUES(?1,?2,?3,?4,'save',?5)",
            params![run_id, revision, request_id, at_ms, payload],
        )?;
        transaction.execute(
            "INSERT INTO checkpoint VALUES(?1,?2,?3,?4,?5)",
            params![run_id, revision, at_ms, state, pending_json],
        )?;
        for (device, key, quantity) in snapshot.points() {
            let count = transaction.execute("INSERT INTO live_point(run_id,device_id,spec_id,point_key,seq,raw,remainder,quality)
                SELECT ?1,?2,spec_id,?3,?4,?5,?6,'ok' FROM run_member WHERE run_id=?1 AND device_id=?2
                ON CONFLICT(run_id,device_id,point_key) DO UPDATE SET seq=excluded.seq,raw=excluded.raw,
                    remainder=excluded.remainder,quality=excluded.quality",
                params![run_id,device,key,revision,quantity.raw,quantity.remainder])?;
            if count != 1 {
                return Err(StoreError::Invalid("缺少场景成员"));
            }
            transaction.execute(
                "INSERT INTO sample SELECT run_id,device_id,spec_id,point_key,?4,raw,quality
                FROM live_point WHERE run_id=?1 AND device_id=?2 AND point_key=?3
                ON CONFLICT(run_id,device_id,point_key,at_ms) DO NOTHING",
                params![run_id, device, key, at_ms],
            )?;
        }
        transaction.execute(
            "INSERT INTO audit_log(request_id,event,real_utc_ms,revision,detail)
            VALUES(?1,'checkpoint',?2,?3,?4)",
            params![request_id, now_ms(), revision, payload],
        )?;
        transaction.commit()?;
        Ok(())
    }
}
