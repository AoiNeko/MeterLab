use crate::api::Problem;
use meter_model::Cursor;
use meter_protocol_sdk::{Binding, Fault, HostSession, Reading, Unit, MAX_FRAME};
use meter_store::Workspace;
use serde::Deserialize;
use serde_json::{json, Value};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Probe {
    cursor: Cursor,
    plugin: String,
    frame_hex: String,
    #[serde(default)]
    via_gateway: bool,
    parameters: Option<Value>,
}

fn show(bytes: &[u8]) -> String {
    bytes
        .iter()
        .map(|byte| format!("{byte:02X}"))
        .collect::<Vec<_>>()
        .join(" ")
}

pub fn exchange(workspace: &Workspace, request: Probe) -> Result<Value, Problem> {
    let point = meter_engine::snapshot(request.cursor)?;
    if request.via_gateway && !point.online {
        return Err(Problem::new(
            "LINK_DOWN",
            "网关上联中断，请改用本地试解或切换仿真时刻",
            "via_gateway",
        ));
    }
    let plugin = meter_protocols::find(&request.plugin)
        .map_err(|_| Problem::new("PLUGIN_MISSING", "此配置尚无可执行插件", "plugin"))?;
    let mut binding: Binding = serde_json::from_value(workspace.probe_binding(&request.plugin)?)?;
    if let Some(parameters) = request.parameters {
        binding.parameters = parameters;
    }
    let endpoint = binding.address;
    let mut session = HostSession::open(plugin, binding)?;
    let compact: String = request
        .frame_hex
        .chars()
        .filter(|ch| !ch.is_ascii_whitespace())
        .collect();
    if compact.is_empty() || compact.len() > MAX_FRAME * 2 {
        return Err(Fault::Malformed.into());
    }
    let frame = hex::decode(compact).map_err(|_| Fault::Malformed)?;
    let result = session.transact(&frame, |key| {
        if key != "energy.import" {
            return Err(Fault::Forbidden);
        }
        Ok(Reading {
            raw: point.electricity.raw,
            unit: Unit::MilliWattHour,
        })
    })?;
    Ok(json!({
        "plugin":request.plugin,"address":endpoint,"at_s":request.cursor.elapsed_s,
        "request":show(&frame),"response":show(&result.response),"rejected":result.rejected,
        "raw_mwh":point.electricity.raw, "point":"energy.import", "via_gateway":request.via_gateway
    }))
}
