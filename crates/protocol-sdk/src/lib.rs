use serde::{Deserialize, Serialize};
use serde_json::Value;
use thiserror::Error;

pub const API_MAJOR: u16 = 1;
pub const MAX_FRAME: usize = 4096;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Profile {
    TcpMbap,
    UdpDatagram,
    SerialRtu,
    SerialHdlc,
    TcpWrapper,
    UdpWrapper,
    VirtualBytes,
    CarrierModule,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Role {
    Server,
    Client,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum Capability {
    Read,
    Write,
    Action,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Manifest {
    pub id: String,
    pub version: String,
    pub api_major: u16,
    pub profiles: Vec<Profile>,
    pub roles: Vec<Role>,
    pub capabilities: Vec<Capability>,
    pub max_frame_bytes: usize,
}

impl Manifest {
    pub fn parse(json: &str) -> Result<Self, Fault> {
        let manifest: Self = serde_json::from_str(json).map_err(|_| Fault::Manifest)?;
        if manifest.api_major != API_MAJOR {
            return Err(Fault::Api);
        }
        let valid_id = (1..=64).contains(&manifest.id.len())
            && manifest.id.as_bytes()[0].is_ascii_lowercase()
            && manifest.id.as_bytes()[manifest.id.len() - 1].is_ascii_alphanumeric()
            && manifest.id.bytes().all(|byte| {
                byte.is_ascii_lowercase() || byte.is_ascii_digit() || matches!(byte, b'-' | b'.')
            });
        let parts: Vec<_> = manifest.version.split('.').collect();
        if !valid_id
            || parts.len() != 3
            || parts.iter().any(|part| {
                part.is_empty()
                    || (part.len() > 1 && part.starts_with('0'))
                    || !part.bytes().all(|byte| byte.is_ascii_digit())
                    || part.parse::<u16>().is_err()
            })
            || !(1..=MAX_FRAME).contains(&manifest.max_frame_bytes)
            || manifest.profiles.is_empty()
            || manifest.roles.is_empty()
            || manifest.capabilities.is_empty()
        {
            return Err(Fault::Manifest);
        }
        Ok(manifest)
    }
}

#[derive(Debug, Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct Binding {
    pub profile: Profile,
    pub role: Role,
    pub address: u16,
    pub point: String,
    pub parameters: Value,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
pub enum Unit {
    #[serde(rename = "mWh")]
    MilliWattHour,
    #[serde(rename = "mL")]
    Millilitre,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize)]
pub struct Reading {
    pub raw: i64,
    pub unit: Unit,
}

#[derive(Debug, Error, Clone, Copy, PartialEq, Eq)]
pub enum Fault {
    #[error("插件清单字段不合法")]
    Manifest,
    #[error("插件与宿主版本不兼容")]
    Api,
    #[error("链路、角色或映射配置不兼容")]
    Config,
    #[error("报文长度、协议标识或字节格式不正确")]
    Malformed,
    #[error("尚未收到完整报文")]
    Incomplete,
    #[error("试解一次只能输入一帧")]
    Trailing,
    #[error("目标地址不属于此绑定")]
    Address,
    #[error("能力、点位或操作未授权")]
    Forbidden,
    #[error("数值越界或工程单位不匹配")]
    Range,
    #[error("报文或上下文超出预算")]
    Budget,
    #[error("会话已过期或无响应")]
    Timeout,
}

impl Fault {
    pub fn code(self) -> &'static str {
        match self {
            Self::Manifest => "SDK_MANIFEST",
            Self::Api => "SDK_API",
            Self::Config => "SDK_CONFIG",
            Self::Malformed => "FRAME_INVALID",
            Self::Incomplete => "FRAME_SHORT",
            Self::Trailing => "FRAME_EXTRA",
            Self::Address => "ROUTE_MISS",
            Self::Forbidden => "ACCESS_DENIED",
            Self::Range => "VALUE_RANGE",
            Self::Budget => "LIMIT_REACHED",
            Self::Timeout => "SESSION_TIMEOUT",
        }
    }
}

pub enum Boundary {
    Need(usize),
    Frame(usize),
}

pub enum Intent {
    Read(String),
    Write(String, Reading),
    Action(String, Value),
}

pub enum Decoded {
    Request {
        target: u16,
        ticket: Vec<u8>,
        intent: Intent,
    },
    Reject {
        target: u16,
        response: Vec<u8>,
    },
}

pub trait Protocol: Send + Sync {
    fn manifest(&self) -> &'static str;
    fn open(&self, binding: &Binding) -> Result<Box<dyn Session>, Fault>;
}

pub trait Session: Send {
    fn boundary(&self, buffer: &[u8]) -> Result<Boundary, Fault>;
    fn decode(&mut self, frame: &[u8]) -> Result<Decoded, Fault>;
    fn encode(&mut self, ticket: &[u8], reading: Result<Reading, Fault>)
        -> Result<Exchange, Fault>;
    fn timeout(&mut self) -> Result<(), Fault> {
        Err(Fault::Timeout)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Exchange {
    pub response: Vec<u8>,
    pub rejected: bool,
}

impl Exchange {
    pub fn reply(response: Vec<u8>) -> Self {
        Self {
            response,
            rejected: false,
        }
    }

    pub fn exception(response: Vec<u8>) -> Self {
        Self {
            response,
            rejected: true,
        }
    }
}

pub struct HostSession {
    binding: Binding,
    limit: usize,
    session: Box<dyn Session>,
}

impl HostSession {
    pub fn open(plugin: &dyn Protocol, binding: Binding) -> Result<Self, Fault> {
        let manifest = Manifest::parse(plugin.manifest())?;
        if !manifest.profiles.contains(&binding.profile)
            || !manifest.roles.contains(&binding.role)
            || binding.point.is_empty()
            || binding.point.len() > 128
        {
            return Err(Fault::Config);
        }
        if binding.role != Role::Server || manifest.capabilities.as_slice() != [Capability::Read] {
            return Err(Fault::Forbidden);
        }
        let session = plugin.open(&binding)?;
        Ok(Self {
            binding,
            session,
            limit: manifest.max_frame_bytes,
        })
    }

    pub fn boundary(&self, buffer: &[u8]) -> Result<Boundary, Fault> {
        let boundary = self.session.boundary(buffer)?;
        match boundary {
            Boundary::Need(size) if size > buffer.len() && size <= self.limit => Ok(boundary),
            Boundary::Frame(size) if size > 0 && size <= self.limit && size <= buffer.len() => {
                Ok(boundary)
            }
            _ => Err(Fault::Budget),
        }
    }

    pub fn transact(
        &mut self,
        frame: &[u8],
        read: impl FnOnce(&str) -> Result<Reading, Fault>,
    ) -> Result<Exchange, Fault> {
        match self.boundary(frame)? {
            Boundary::Need(_) => return Err(Fault::Incomplete),
            Boundary::Frame(size) if size != frame.len() => return Err(Fault::Trailing),
            _ => {}
        }
        let result = match self.session.decode(frame)? {
            Decoded::Request {
                target,
                ticket,
                intent,
            } => {
                if target != self.binding.address {
                    return Err(Fault::Address);
                }
                if ticket.len() > 256 {
                    return Err(Fault::Budget);
                }
                let Intent::Read(point) = intent else {
                    return Err(Fault::Forbidden);
                };
                if point != self.binding.point {
                    return Err(Fault::Forbidden);
                }
                let value = read(&point);
                let mut result = self.session.encode(&ticket, value)?;
                result.rejected |= value.is_err();
                result
            }
            Decoded::Reject { target, response } => {
                if target != self.binding.address {
                    return Err(Fault::Address);
                }
                Exchange::exception(response)
            }
        };
        if result.response.is_empty() || result.response.len() > self.limit {
            return Err(Fault::Budget);
        }
        Ok(result)
    }

    pub fn timeout(&mut self) -> Result<(), Fault> {
        self.session.timeout()
    }
}
