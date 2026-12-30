mod modbus;
mod private;

pub use modbus::ModbusTcp;
pub use private::PrivateDemo;

use meter_protocol_sdk::{Fault, Manifest, Protocol, Reading, Unit};

pub const BUILTINS: [&dyn Protocol; 2] = [&ModbusTcp, &PrivateDemo];

pub fn find(id: &str) -> Result<&'static dyn Protocol, Fault> {
    for plugin in BUILTINS {
        if Manifest::parse(plugin.manifest())?.id == id {
            return Ok(plugin);
        }
    }
    Err(Fault::Config)
}

fn counts(reading: Reading, step_wh: u32) -> Result<u32, Fault> {
    if reading.unit != Unit::MilliWattHour || reading.raw < 0 || step_wh == 0 {
        return Err(Fault::Range);
    }
    u32::try_from(reading.raw / (i64::from(step_wh) * 1000)).map_err(|_| Fault::Range)
}
