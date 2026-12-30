use serde::{Deserialize, Serialize};
use thiserror::Error;

pub const DURATION_S: u32 = 900;
pub const ENGINE_VERSION: &str = "s01.1";

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Incident {
    #[default]
    Changeover,
    UplinkDown,
    Normal,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Plan {
    pub amps: u32,
    pub demand_w: u32,
    pub incident: Incident,
    pub from_s: u32,
    pub to_s: u32,
}

impl Default for Plan {
    fn default() -> Self {
        Self {
            amps: 20,
            demand_w: 2400,
            incident: Incident::Changeover,
            from_s: 300,
            to_s: 600,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Cursor {
    pub plan: Plan,
    pub elapsed_s: u32,
}

#[derive(Debug, Error)]
#[error("{field}: {message}")]
pub struct Invalid {
    pub field: &'static str,
    pub message: &'static str,
}

impl Cursor {
    pub fn validate(&self) -> Result<(), Invalid> {
        let plan = self.plan;
        if !matches!(plan.amps, 10 | 20) {
            return Err(Invalid {
                field: "amps",
                message: "供电限流只支持 10 A 或 20 A",
            });
        }
        if plan.demand_w > 5000 {
            return Err(Invalid {
                field: "demand_w",
                message: "功率范围为 0 至 5000 W",
            });
        }
        if plan.from_s >= plan.to_s || plan.to_s > DURATION_S {
            return Err(Invalid {
                field: "from_s",
                message: "事件起止时间必须位于场景内，且结束晚于开始",
            });
        }
        if self.elapsed_s > DURATION_S {
            return Err(Invalid {
                field: "elapsed_s",
                message: "超出 15 分钟场景",
            });
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Quantity {
    pub raw: i64,
    pub remainder: i64,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Snapshot {
    pub cursor: Cursor,
    pub position: String,
    pub online: bool,
    pub capacity_w: u32,
    pub power_w: u32,
    pub electricity: Quantity,
    pub water: Quantity,
    pub gas: Quantity,
    pub heat: Quantity,
}

impl Snapshot {
    pub fn points(&self) -> [(&'static str, &'static str, Quantity); 4] {
        [
            ("EM-01", "energy.import", self.electricity),
            ("WM-01", "water.volume", self.water),
            ("GM-01", "gas.volume.operating", self.gas),
            ("HM-01", "heat.delivered", self.heat),
        ]
    }
}
