use meter_protocol_sdk::{Binding, Boundary, Fault, HostSession, Profile, Reading, Role, Unit};
use meter_protocols::find;
use serde_json::json;

fn read_snapshot(key: &str) -> Result<Reading, Fault> {
    match key {
        "energy.import" => Ok(Reading {
            raw: 100_400_000,
            unit: Unit::MilliWattHour,
        }),
        _ => Err(Fault::Forbidden),
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let cases = [
        (
            "modbus-tcp",
            Profile::TcpMbap,
            17,
            json!({"offset":0,"wh_per_count":1,"high_word_first":true}),
            "000100000006110300000002",
        ),
        (
            "private-demo",
            Profile::VirtualBytes,
            1,
            json!({"command":33}),
            "21",
        ),
    ];
    for (name, profile, address, parameters, request) in cases {
        let binding = Binding {
            profile,
            role: Role::Server,
            address,
            point: "energy.import".to_owned(),
            parameters,
        };
        let mut session = HostSession::open(find(name)?, binding)?;
        let frame = hex::decode(request)?;
        if let Boundary::Need(total) = session.boundary(&frame[..frame.len() / 2])? {
            println!("{name}: 等待完整的 {total} 字节帧");
        }
        let reply = session.transact(&frame, read_snapshot)?;
        println!("{name}: {request} -> {}", hex::encode_upper(reply.response));
    }
    Ok(())
}
