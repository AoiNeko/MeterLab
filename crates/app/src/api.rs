use crate::probe::{self, Probe};
use meter_engine::{preview, Preview};
use meter_model::{Cursor, Invalid, Plan, ENGINE_VERSION};
use meter_protocol_sdk::Fault;
use meter_store::{Current, StoreError, Workspace};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::path::PathBuf;

#[derive(Default)]
pub struct Service {
    workspace: Option<Workspace>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Request {
    v: u16,
    id: String,
    expected_revision: Option<i64>,
    command: Command,
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
enum Command {
    OpenWorkspace { dir: PathBuf },
    GetWorkspace,
    CloseWorkspace,
    Preview { cursor: Cursor },
    SaveCheckpoint { cursor: Cursor },
    Probe { input: Probe },
    ExportWorkspace,
    InspectBackup { name: String },
    RestoreWorkspace { name: String, sha256: String },
}

#[derive(Debug, Serialize)]
pub(crate) struct Problem {
    code: &'static str,
    message: String,
    field: &'static str,
    retryable: bool,
}

impl Problem {
    pub(crate) fn new(code: &'static str, message: impl Into<String>, field: &'static str) -> Self {
        Self {
            code,
            message: message.into(),
            field,
            retryable: matches!(code, "REV_CONFLICT" | "LINK_DOWN" | "IO"),
        }
    }
}

impl From<Invalid> for Problem {
    fn from(error: Invalid) -> Self {
        Self::new("INVALID_SCENARIO", error.message, error.field)
    }
}

impl From<Fault> for Problem {
    fn from(error: Fault) -> Self {
        let field = match error {
            Fault::Config | Fault::Api | Fault::Manifest => "parameters",
            _ => "frame_hex",
        };
        Self::new(error.code(), error.to_string(), field)
    }
}

impl From<serde_json::Error> for Problem {
    fn from(_: serde_json::Error) -> Self {
        Self::new(
            "BAD_JSON",
            "字段、类型或 JSON 格式不符合接口约定",
            "command",
        )
    }
}

impl From<StoreError> for Problem {
    fn from(error: StoreError) -> Self {
        match error {
            StoreError::Conflict => {
                Self::new("REV_CONFLICT", error.to_string(), "expected_revision")
            }
            StoreError::Reused => Self::new("ID_REUSED", error.to_string(), "id"),
            StoreError::Io(_) => Self::new("IO", "文件不可读写，请检查路径与可用空间", "dir"),
            StoreError::Sql(_) => Self::new(
                "SQLITE",
                "数据库结构或写入异常，请核对工作区版本与约束",
                "workspace",
            ),
            StoreError::Zip(_) | StoreError::Json(_) => {
                Self::new("BAD_ARCHIVE", "无法读取备份数据或清单", "name")
            }
            StoreError::Invalid(reason) => Self::new("INVALID_WORKSPACE", reason, "workspace"),
        }
    }
}

fn verify(current: &Current) -> Result<Preview, Problem> {
    let view = preview(current.snapshot.cursor)?;
    if view.snapshot != current.snapshot || serde_json::to_value(&view.pending)? != current.pending
    {
        return Err(Problem::new(
            "CHECKPOINT_MISMATCH",
            "检查点或待执行动作无法复现",
            "checkpoint",
        ));
    }
    Ok(view)
}

fn view(workspace: &Workspace) -> Result<Value, Problem> {
    let current = workspace.current()?;
    Ok(
        json!({"revision":current.revision,"run_id":current.run_id,"engine":ENGINE_VERSION,
        "preview":verify(&current)?,"catalog":workspace.catalog()?,"backups":workspace.archives()?}),
    )
}

impl Service {
    pub fn dispatch(&mut self, input: &[u8]) -> String {
        let mut id = String::new();
        let reply = (|| {
            if input.len() > 65536 {
                return Err(Problem::new(
                    "INVALID_SIZE",
                    "命令不能超过 64 KiB",
                    "command",
                ));
            }
            let body: Value = serde_json::from_slice(input)?;
            id = body
                .get("id")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_owned();
            if !(1..=96).contains(&id.len())
                || !id
                    .bytes()
                    .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.'))
            {
                return Err(Problem::new(
                    "INVALID_ID",
                    "请求编号必须为 1 至 96 个安全字符",
                    "id",
                ));
            }
            let request: Request = serde_json::from_value(body)?;
            self.handle(request)
        })();
        match reply {
            Ok(data) => json!({"v":1,"id":id,"data":data}),
            Err(error) => json!({"v":1,"id":id,"error":error}),
        }
        .to_string()
    }

    fn handle(&mut self, request: Request) -> Result<Value, Problem> {
        if request.v != 1 {
            return Err(Problem::new("BAD_VERSION", "仅支持 API v1", "v"));
        }
        let revision = || {
            request.expected_revision.ok_or_else(|| {
                Problem::new("MISSING_REVISION", "写操作需要版本号", "expected_revision")
            })
        };
        match request.command {
            Command::OpenWorkspace { dir } => {
                if self.workspace.is_some() {
                    return Err(Problem::new("ALREADY_OPEN", "请先关闭当前工作区", "dir"));
                }
                let initial = preview(Cursor {
                    plan: Plan::default(),
                    elapsed_s: 450,
                })?;
                let db = Workspace::open(
                    &dir,
                    &initial.snapshot,
                    &serde_json::to_value(initial.pending)?,
                )?;
                let result = view(&db)?;
                self.workspace = Some(db);
                Ok(result)
            }
            Command::CloseWorkspace => {
                self.workspace = None;
                Ok(json!({"closed":true}))
            }
            Command::Preview { cursor } => Ok(serde_json::to_value(preview(cursor)?)?),
            command => {
                let db = self
                    .workspace
                    .as_mut()
                    .ok_or_else(|| Problem::new("NOT_OPEN", "请先打开工作区", "dir"))?;
                match command {
                    Command::GetWorkspace => view(db),
                    Command::SaveCheckpoint { cursor } => {
                        let frame = preview(cursor)?;
                        db.save(
                            &request.id,
                            revision()?,
                            &frame.snapshot,
                            &serde_json::to_value(frame.pending)?,
                        )?;
                        view(db)
                    }
                    Command::Probe { input } => probe::exchange(db, input),
                    Command::ExportWorkspace => Ok(serde_json::to_value(db.export(revision()?)?)?),
                    Command::InspectBackup { name } => {
                        let inspection = db.inspect(&name)?;
                        verify(&inspection.current)?;
                        Ok(serde_json::to_value(inspection)?)
                    }
                    Command::RestoreWorkspace { name, sha256 } => {
                        db.restore(&request.id, revision()?, &name, &sha256, |current| {
                            verify(current).is_ok()
                        })?;
                        view(db)
                    }
                    _ => unreachable!(),
                }
            }
        }
    }
}
