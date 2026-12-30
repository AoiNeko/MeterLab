use crate::counts;
use meter_protocol_sdk::{
    Binding, Boundary, Decoded, Exchange, Fault, Intent, Protocol, Reading, Session,
};
use serde::Deserialize;

pub struct PrivateDemo;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Config {
    command: u8,
}

struct PrivateSession {
    command: u8,
    point: String,
    address: u16,
}

impl Protocol for PrivateDemo {
    fn manifest(&self) -> &'static str {
        include_str!("../manifests/private-demo.json")
    }

    fn open(&self, binding: &Binding) -> Result<Box<dyn Session>, Fault> {
        let config: Config =
            serde_json::from_value(binding.parameters.clone()).map_err(|_| Fault::Config)?;
        Ok(Box::new(PrivateSession {
            command: config.command,
            point: binding.point.clone(),
            address: binding.address,
        }))
    }
}

impl Session for PrivateSession {
    fn boundary(&self, buffer: &[u8]) -> Result<Boundary, Fault> {
        Ok(if buffer.is_empty() {
            Boundary::Need(1)
        } else {
            Boundary::Frame(1)
        })
    }

    fn decode(&mut self, frame: &[u8]) -> Result<Decoded, Fault> {
        if frame != [self.command] {
            return Err(Fault::Malformed);
        }
        Ok(Decoded::Request {
            target: self.address,
            ticket: vec![],
            intent: Intent::Read(self.point.clone()),
        })
    }

    fn encode(
        &mut self,
        _ticket: &[u8],
        reading: Result<Reading, Fault>,
    ) -> Result<Exchange, Fault> {
        Ok(Exchange::reply(counts(reading?, 1)?.to_le_bytes().to_vec()))
    }
}
