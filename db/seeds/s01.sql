PRAGMA foreign_keys = ON;
BEGIN IMMEDIATE;
INSERT INTO project VALUES ('home','住宅用能实验室','Asia/Shanghai');

INSERT INTO device_kind VALUES
('electricity','电表','meter.electric','["meter","tariff"]'),
('water','水表','meter.flow','["meter","valve"]'),
('gas','气表','meter.flow','["meter","valve"]'),
('heat','热表','meter.heat','["meter","temperature"]'),
('changeover','换向开关','switch.position','["switch","interlock"]'),
('gateway','网关','gateway.translate','["route"]'),
('dcu','集中器','dcu.poll','["collect","cache","outbox"]');

INSERT INTO model VALUES
('E1','electricity','MeterLab','A1'),
('W1','water','MeterLab','B1'),
('G1','gas','MeterLab','B1'),
('H1','heat','MeterLab','A1'),
('SW2','changeover','MeterLab','A2'),
('GW1','gateway','MeterLab','C1'),
('DC1','dcu','MeterLab','C1');

INSERT INTO firmware(model_id,version,notes)
SELECT id,'demo-1.0','联调示例，无固件镜像' FROM model;

INSERT INTO spec_revision VALUES
('E1@1','E1',1,'demo-1.0','draft','{"供电":"单相 220 V","电流规格":"5(60) A","功率因数":"0.90","供电方式":"独立供电"}'),
('W1@1','W1',1,'demo-1.0','draft','{"公称口径":"DN15","常用流量":"2.5 m³/h","供电方式":"电池"}'),
('G1@1','G1',1,'demo-1.0','draft','{"规格":"G2.5","计量口径":"工况体积","供电方式":"电池"}'),
('H1@1','H1',1,'demo-1.0','draft','{"供回水温度":"55 / 45 ℃","循环流量":"0.30 m³/h","供电方式":"独立供电"}'),
('SW2@1','SW2',1,'demo-1.0','draft','{"位置":"A / OFF / B","切换策略":"先断后合","联动对象":"负载支路"}'),
('GW1@1','GW1',1,'demo-1.0','draft','{"上行":"Modbus TCP","下行":"虚拟 RTU","转发模式":"按需转换"}'),
('DC1@1','DC1',1,'demo-1.0','draft','{"采集周期":"60 s","缓存时效":"120 s","离线策略":"按序补报"}');

INSERT INTO point_def(spec_id,key,label,kind,unit,access) VALUES
('E1@1','energy.import','正向有功电量','counter','mWh','r'),
('E1@1','power.active','瞬时有功功率','gauge','W','r'),
('W1@1','water.volume','累计用水量','counter','mL','r'),
('G1@1','gas.volume.operating','累计工况气量','counter','mL','r'),
('H1@1','heat.delivered','累计供热量','counter','mWh','r'),
('SW2@1','switch.position','实际位置','state','enum','r'),
('SW2@1','switch.request','请求换向','action','enum','execute'),
('GW1@1','gateway.uplink','上联状态','state','bool','r'),
('DC1@1','collector.queue','待补报条数','gauge','条','r');

UPDATE spec_revision SET state='published';

INSERT INTO plugin_package(plugin_id,version,api_major,runtime,manifest) VALUES
('modbus-tcp','1.0.0',1,'builtin','{"id":"modbus-tcp","version":"1.0.0","api_major":1,"profiles":["tcp_mbap"],"roles":["server"],"capabilities":["read"],"max_frame_bytes":260}'),
('private-demo','1.0.0',1,'builtin','{"id":"private-demo","version":"1.0.0","api_major":1,"profiles":["virtual_bytes","udp_datagram"],"roles":["server"],"capabilities":["read"],"max_frame_bytes":4}'),
('dlms-cosem','0.1.0',1,'template','{"id":"dlms-cosem","version":"0.1.0","api_major":1,"profiles":["tcp_wrapper","udp_wrapper","serial_hdlc"],"requires":["object_list","access_profile"]}'),
('ansi-c12','0.1.0',1,'template','{"id":"ansi-c12","version":"0.1.0","api_major":1,"requires":["edition","table_layout","access_profile"]}');

INSERT INTO mapping_revision VALUES
('em-mb-v1','E1@1','modbus-tcp','1.0.0','tcp_mbap','draft'),
('em-private-v1','E1@1','private-demo','1.0.0','virtual_bytes','draft'),
('em-dlms-draft','E1@1','dlms-cosem','0.1.0','tcp_wrapper','draft'),
('em-ansi-draft','E1@1','ansi-c12','0.1.0','pending','draft');

INSERT INTO mapping_entry VALUES
('em-mb-v1','E1@1','energy.import','03:0+2','{"offset":0,"wh_per_count":1,"high_word_first":true}'),
('em-private-v1','E1@1','energy.import','0x21','{"command":33}'),
('em-dlms-draft','E1@1','energy.import','3:1-0:1.8.0*255:2','{"class_id":3,"ln":"1-0:1.8.0*255","attribute":2,"scaler":0,"unit":"Wh"}'),
('em-ansi-draft','E1@1','energy.import','table:23','{"table":23,"layout":null}');

UPDATE mapping_revision SET state='published' WHERE id IN ('em-mb-v1','em-private-v1');

INSERT INTO device(project_id,id,serial,label,spec_id,settings) VALUES
('home','EM-01','EM000173','单相电能表','E1@1','{"initial_mwh":100000000}'),
('home','WM-01','WM000115','冷水表','W1@1','{"initial_ml":12000000}'),
('home','GM-01','GM000123','燃气表','G1@1','{"initial_ml":8000000}'),
('home','HM-01','HM000165','热量表','H1@1','{"initial_mwh":50000000}'),
('home','SW-01','SW000012','换向开关','SW2@1','{"initial_position":"A"}'),
('home','GW-01','GW000009','通信网关','GW1@1','{"independent":true}');

INSERT INTO endpoint(project_id,id,transport,family,profile,mode,resource_key) VALUES
('home','north','tcp','ipv4','tcp_mbap','listen','tcp://127.0.0.1:1502'),
('home','demo','virtual','local','virtual_bytes','loopback','virtual:private-01');

INSERT INTO binding VALUES
('home','electric-modbus','north','EM-01','E1@1','em-mb-v1','tcp_mbap','server','unit','17',1),
('home','electric-private','demo','EM-01','E1@1','em-private-v1','virtual_bytes','server','direct','1',1);

INSERT INTO topology_edge VALUES
('home','supply','SW-01','EM-01','load','{"powers":"load_only"}'),
('home','communication','GW-01','EM-01','virtual:bus-01','{"unit":17,"station":1}');

INSERT INTO rule_revision VALUES
('home','morning@1','s01.1','{"amps":20,"demand_w":2400,"incident":"changeover","from_s":300,"to_s":600}');

INSERT INTO scenario VALUES ('home','S-01','住宅早高峰',1768431600000,900000,1000,20260115);
INSERT INTO scenario_member SELECT project_id,'S-01',id,'morning@1' FROM device WHERE project_id='home';
INSERT INTO planned_event VALUES
('home','S-01',1,'SW-01',300000,'{"position":"OFF"}'),
('home','S-01',2,'SW-01',600000,'{"position":"B"}');
COMMIT;
