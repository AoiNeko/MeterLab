use meter_model::{Cursor, Incident, Invalid, Plan, Quantity, Snapshot, DURATION_S};
use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
pub struct Event {
    pub at_s: u32,
    pub device: &'static str,
    pub title: &'static str,
}

#[derive(Debug, Serialize)]
pub struct PlotPoint {
    pub at_s: u32,
    pub electricity: i64,
    pub reference: i64,
    pub water: i64,
    pub gas: i64,
    pub heat: i64,
}

#[derive(Debug, Serialize)]
pub struct Preview {
    pub snapshot: Snapshot,
    pub series: Vec<PlotPoint>,
    pub events: Vec<Event>,
    pub pending: Vec<Event>,
}

fn overlap(elapsed: u32, start: u32, end: u32) -> u32 {
    elapsed.min(end).saturating_sub(start)
}

fn accumulate(initial: i64, units_per_hour: i64, seconds: u32) -> Quantity {
    let numerator = units_per_hour * i64::from(seconds);
    Quantity {
        raw: initial + numerator / 3600,
        remainder: numerator % 3600,
    }
}

fn calculate(cursor: Cursor) -> Snapshot {
    let Cursor { elapsed_s, plan } = cursor;
    let in_event = (plan.from_s..plan.to_s).contains(&elapsed_s);
    let switching = plan.incident == Incident::Changeover;
    let lost = if switching {
        overlap(elapsed_s, plan.from_s, plan.to_s)
    } else {
        0
    };
    let capacity_w = (220 * plan.amps * 90 / 100).min(5000);
    let available_w = plan.demand_w.min(capacity_w);
    let position = if switching && in_event {
        "OFF"
    } else if switching && elapsed_s >= plan.to_s {
        "B"
    } else {
        "A"
    };
    Snapshot {
        cursor,
        position: position.into(),
        online: !(plan.incident == Incident::UplinkDown && in_event),
        capacity_w,
        power_w: if switching && in_event {
            0
        } else {
            available_w
        },
        electricity: accumulate(100_000_000, i64::from(available_w) * 1000, elapsed_s - lost),
        water: accumulate(12_000_000, 600_000, overlap(elapsed_s, 240, 600)),
        gas: accumulate(8_000_000, 300_000, overlap(elapsed_s, 180, 540)),
        heat: accumulate(50_000_000, 1_163 * 300 * (55 - 45), elapsed_s),
    }
}

pub fn snapshot(cursor: Cursor) -> Result<Snapshot, Invalid> {
    cursor.validate()?;
    Ok(calculate(cursor))
}

fn timeline(plan: Plan) -> Vec<Event> {
    let mut events = vec![
        Event {
            at_s: 0,
            device: "S-01",
            title: "开始计量",
        },
        Event {
            at_s: 180,
            device: "GM-01",
            title: "开始用气",
        },
        Event {
            at_s: 240,
            device: "WM-01",
            title: "开始用水",
        },
        Event {
            at_s: 540,
            device: "GM-01",
            title: "停止用气",
        },
        Event {
            at_s: 600,
            device: "WM-01",
            title: "停止用水",
        },
        Event {
            at_s: DURATION_S,
            device: "S-01",
            title: "场景结束",
        },
    ];
    let transition = match plan.incident {
        Incident::Changeover => Some(("SW-01", "断开负载", "合至 B 路")),
        Incident::UplinkDown => Some(("GW-01", "上联中断", "上联恢复")),
        Incident::Normal => None,
    };
    if let Some((device, start, end)) = transition {
        events.push(Event {
            at_s: plan.from_s,
            device,
            title: start,
        });
        events.push(Event {
            at_s: plan.to_s,
            device,
            title: end,
        });
    }
    events.sort_by_key(|event| {
        (
            event.at_s,
            event.device == "S-01" && event.at_s > 0,
            event.device,
        )
    });
    events
}

pub fn preview(cursor: Cursor) -> Result<Preview, Invalid> {
    let snapshot = snapshot(cursor)?;
    let plan = cursor.plan;
    let events = timeline(plan);
    let pending = events
        .iter()
        .filter(|event| event.at_s > cursor.elapsed_s)
        .cloned()
        .collect();
    let mut times: Vec<u32> = (0..=DURATION_S).step_by(30).collect();
    times.extend([plan.from_s, plan.to_s, cursor.elapsed_s]);
    times.sort_unstable();
    times.dedup();
    let series = times
        .into_iter()
        .map(|at_s| {
            let point = calculate(Cursor {
                plan,
                elapsed_s: at_s,
            });
            let reference = accumulate(
                100_000_000,
                i64::from(plan.demand_w.min(point.capacity_w)) * 1000,
                at_s,
            );
            PlotPoint {
                at_s,
                electricity: point.electricity.raw,
                reference: reference.raw,
                water: point.water.raw,
                gas: point.gas.raw,
                heat: point.heat.raw,
            }
        })
        .collect();
    Ok(Preview {
        snapshot,
        series,
        events,
        pending,
    })
}
