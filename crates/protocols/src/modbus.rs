use crate::counts;
use meter_protocol_sdk::{
    Binding, Boundary, Decoded, Exchange, Fault, Intent, Protocol, Reading, Session,
};
use serde::Deserialize;

pub struct ModbusTcp;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Register {
    offset: u16,
    wh_per_count: u32,
    high_word_first: bool,
}

struct ModbusSession {
    point: String,
    mapping: Register,
}

impl Protocol for ModbusTcp {
    fn manifest(&self) -> &'static str {
        include_str!("../manifests/modbus-tcp.json")
    }

    fn open(&self, binding: &Binding) -> Result<Box<dyn Session>, Fault> {
        let mapping: Register =
            serde_json::from_value(binding.parameters.clone()).map_err(|_| Fault::Config)?;
        if binding.address > 255 || mapping.offset == u16::MAX || mapping.wh_per_count == 0 {
            return Err(Fault::Config);
        }
        Ok(Box::new(ModbusSession {
            point: binding.point.clone(),
            mapping,
        }))
    }
}

fn exception(ticket: &[u8], code: u8) -> Vec<u8> {
    vec![
        ticket[0],
        ticket[1],
        0,
        0,
        0,
        3,
        ticket[2],
        ticket[3] | 0x80,
        code,
    ]
}

impl Session for ModbusSession {
    fn boundary(&self, buffer: &[u8]) -> Result<Boundary, Fault> {
        if buffer.len() < 6 {
            return Ok(Boundary::Need(6));
        }
        let length = usize::from(u16::from_be_bytes([buffer[4], buffer[5]]));
        if buffer[2..4] != [0, 0] || !(2..=254).contains(&length) {
            return Err(Fault::Malformed);
        }
        let total = 6 + length;
        Ok(if buffer.len() < total {
            Boundary::Need(total)
        } else {
            Boundary::Frame(total)
        })
    }

    fn decode(&mut self, frame: &[u8]) -> Result<Decoded, Fault> {
        if !matches!(self.boundary(frame)?, Boundary::Frame(size) if size == frame.len()) {
            return Err(Fault::Malformed);
        }
        let target = u16::from(frame[6]);
        let ticket = vec![frame[0], frame[1], frame[6], frame[7]];
        let reject = |code| Decoded::Reject {
            target,
            response: exception(&ticket, code),
        };
        if frame[7] != 3 {
            return Ok(reject(1));
        }
        if frame.len() != 12 {
            return Ok(reject(3));
        }
        let start = u16::from_be_bytes([frame[8], frame[9]]);
        let quantity = u16::from_be_bytes([frame[10], frame[11]]);
        if !(1..=125).contains(&quantity) {
            return Ok(reject(3));
        }
        if start != self.mapping.offset || quantity != 2 {
            return Ok(reject(2));
        }
        Ok(Decoded::Request {
            target,
            ticket,
            intent: Intent::Read(self.point.clone()),
        })
    }

    fn encode(
        &mut self,
        ticket: &[u8],
        reading: Result<Reading, Fault>,
    ) -> Result<Exchange, Fault> {
        if ticket.len() != 4 || ticket[3] != 3 {
            return Err(Fault::Malformed);
        }
        let count = match reading.and_then(|sample| counts(sample, self.mapping.wh_per_count)) {
            Ok(number) => number,
            Err(_) => return Ok(Exchange::exception(exception(ticket, 4))),
        };
        let mut bytes = count.to_be_bytes();
        if !self.mapping.high_word_first {
            bytes.rotate_left(2);
        }
        let mut response = vec![ticket[0], ticket[1], 0, 0, 0, 7, ticket[2], 3, 4];
        response.extend_from_slice(&bytes);
        Ok(Exchange::reply(response))
    }
}
