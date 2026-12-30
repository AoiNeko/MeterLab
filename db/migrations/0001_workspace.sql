PRAGMA foreign_keys = ON;
BEGIN IMMEDIATE;
PRAGMA application_id = 1296843074;

CREATE TABLE schema_migration (
    version INTEGER PRIMARY KEY,
    applied_ms INTEGER NOT NULL,
    name TEXT NOT NULL
) STRICT;

CREATE TABLE workspace (
    singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
    revision INTEGER NOT NULL DEFAULT 0 CHECK (revision >= 0),
    created_ms INTEGER NOT NULL
) STRICT;

CREATE TABLE project (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL CHECK (length(trim(title)) > 0),
    timezone TEXT NOT NULL
) STRICT;

CREATE TABLE device_kind (
    code TEXT PRIMARY KEY,
    label TEXT NOT NULL,
    provider TEXT NOT NULL,
    capabilities TEXT NOT NULL CHECK (json_valid(capabilities) AND json_type(capabilities) = 'array')
) STRICT;

CREATE TABLE asset (
    sha256 TEXT PRIMARY KEY CHECK (length(sha256) = 64 AND sha256 NOT GLOB '*[^0-9a-f]*'),
    mime TEXT NOT NULL,
    bytes BLOB NOT NULL CHECK (length(bytes) BETWEEN 1 AND 16777216)
) STRICT;

CREATE TABLE model (
    id TEXT PRIMARY KEY,
    kind TEXT NOT NULL REFERENCES device_kind(code),
    vendor TEXT NOT NULL,
    hardware TEXT NOT NULL,
    UNIQUE (vendor, id, hardware)
) STRICT;

CREATE TABLE firmware (
    model_id TEXT NOT NULL REFERENCES model(id),
    version TEXT NOT NULL,
    asset_hash TEXT REFERENCES asset(sha256),
    notes TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (model_id, version)
) STRICT;

CREATE TABLE spec_revision (
    id TEXT PRIMARY KEY,
    model_id TEXT NOT NULL REFERENCES model(id),
    ordinal INTEGER NOT NULL CHECK (ordinal > 0),
    firmware_version TEXT NOT NULL,
    state TEXT NOT NULL CHECK (state IN ('draft','published','retired')),
    ratings TEXT NOT NULL CHECK (json_valid(ratings) AND json_type(ratings) = 'object'),
    UNIQUE (model_id, ordinal),
    FOREIGN KEY (model_id, firmware_version) REFERENCES firmware(model_id, version)
) STRICT;

CREATE TABLE spec_asset (
    spec_id TEXT NOT NULL REFERENCES spec_revision(id),
    position INTEGER NOT NULL CHECK (position >= 0),
    asset_hash TEXT NOT NULL REFERENCES asset(sha256),
    kind TEXT NOT NULL CHECK (kind IN ('cover','photo','thumbnail')),
    PRIMARY KEY (spec_id, position)
) STRICT;
CREATE UNIQUE INDEX one_cover ON spec_asset(spec_id) WHERE kind = 'cover';

CREATE TABLE point_def (
    spec_id TEXT NOT NULL REFERENCES spec_revision(id),
    key TEXT NOT NULL,
    label TEXT NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('counter','gauge','state','action')),
    unit TEXT NOT NULL,
    access TEXT NOT NULL CHECK (access IN ('r','rw','execute')),
    definition TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(definition) AND json_type(definition) = 'object'),
    PRIMARY KEY (spec_id, key),
    CHECK ((kind = 'action') = (access = 'execute'))
) STRICT;

CREATE TABLE plugin_package (
    plugin_id TEXT NOT NULL,
    version TEXT NOT NULL,
    api_major INTEGER NOT NULL CHECK (api_major > 0),
    runtime TEXT NOT NULL CHECK (runtime IN ('builtin','wasm','template')),
    manifest TEXT NOT NULL CHECK (json_valid(manifest) AND json_type(manifest) = 'object'),
    asset_hash TEXT REFERENCES asset(sha256),
    PRIMARY KEY (plugin_id, version),
    CHECK (runtime != 'wasm' OR asset_hash IS NOT NULL),
    CHECK (json_extract(manifest,'$.id') IS plugin_id AND json_extract(manifest,'$.version') IS version
           AND json_extract(manifest,'$.api_major') IS api_major)
) STRICT;

CREATE TABLE mapping_revision (
    id TEXT PRIMARY KEY,
    spec_id TEXT NOT NULL REFERENCES spec_revision(id),
    plugin_id TEXT NOT NULL,
    version TEXT NOT NULL,
    profile TEXT NOT NULL,
    state TEXT NOT NULL CHECK (state IN ('draft','published','retired')),
    UNIQUE (id, spec_id),
    UNIQUE (id, spec_id, profile),
    FOREIGN KEY (plugin_id, version) REFERENCES plugin_package(plugin_id, version)
) STRICT;

CREATE TABLE mapping_entry (
    mapping_id TEXT NOT NULL,
    spec_id TEXT NOT NULL,
    point_key TEXT NOT NULL,
    locator TEXT NOT NULL,
    parameters TEXT NOT NULL CHECK (json_valid(parameters) AND json_type(parameters) = 'object'),
    PRIMARY KEY (mapping_id, locator),
    FOREIGN KEY (mapping_id, spec_id) REFERENCES mapping_revision(id, spec_id),
    FOREIGN KEY (spec_id, point_key) REFERENCES point_def(spec_id, key)
) STRICT;

CREATE TABLE device (
    project_id TEXT NOT NULL REFERENCES project(id),
    id TEXT NOT NULL,
    serial TEXT NOT NULL CHECK (length(trim(serial)) > 0),
    label TEXT NOT NULL,
    spec_id TEXT NOT NULL REFERENCES spec_revision(id),
    settings TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(settings) AND json_type(settings) = 'object'),
    revision INTEGER NOT NULL DEFAULT 1 CHECK (revision >= 1),
    PRIMARY KEY (project_id, id),
    UNIQUE (project_id, serial),
    UNIQUE (project_id, id, spec_id)
) STRICT;

CREATE TABLE endpoint (
    project_id TEXT NOT NULL REFERENCES project(id),
    id TEXT NOT NULL,
    transport TEXT NOT NULL CHECK (transport IN ('tcp','udp','serial','hplc','virtual')),
    family TEXT NOT NULL CHECK (family IN ('ipv4','ipv6','local')),
    profile TEXT NOT NULL,
    mode TEXT NOT NULL CHECK (mode IN ('listen','connect','bus','loopback')),
    resource_key TEXT NOT NULL,
    settings TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(settings) AND json_type(settings) = 'object'),
    secret_ref TEXT,
    PRIMARY KEY (project_id, id),
    UNIQUE (project_id, id, profile),
    UNIQUE (project_id, resource_key),
    CHECK ((transport IN ('tcp','udp')) = (family IN ('ipv4','ipv6'))),
    CHECK ((transport IN ('tcp','udp') AND mode IN ('listen','connect')) OR
           (transport IN ('serial','hplc') AND mode = 'bus') OR
           (transport = 'virtual' AND mode IN ('loopback','bus'))),
    CHECK ((profile NOT IN ('tcp_mbap','tcp_wrapper') OR transport IN ('tcp','virtual')) AND
           (profile NOT IN ('udp_datagram','udp_wrapper') OR transport IN ('udp','virtual')) AND
           (profile NOT IN ('serial_rtu','serial_hdlc') OR transport IN ('serial','virtual')) AND
           (profile != 'carrier_module' OR transport IN ('hplc','virtual')))
) STRICT;

CREATE TABLE binding (
    project_id TEXT NOT NULL,
    id TEXT NOT NULL,
    endpoint_id TEXT NOT NULL,
    device_id TEXT NOT NULL,
    spec_id TEXT NOT NULL,
    mapping_id TEXT NOT NULL,
    profile TEXT NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('server','client')),
    route_domain TEXT NOT NULL,
    address TEXT NOT NULL CHECK (length(address) > 0),
    enabled INTEGER NOT NULL DEFAULT 0 CHECK (enabled IN (0,1)),
    PRIMARY KEY (project_id, id),
    FOREIGN KEY (project_id, endpoint_id, profile) REFERENCES endpoint(project_id, id, profile),
    FOREIGN KEY (project_id, device_id, spec_id) REFERENCES device(project_id, id, spec_id),
    FOREIGN KEY (mapping_id, spec_id, profile) REFERENCES mapping_revision(id, spec_id, profile),
    CHECK (profile != 'tcp_mbap' OR (route_domain='unit' AND address=printf('%d',CAST(address AS INTEGER))
           AND CAST(address AS INTEGER) BETWEEN 0 AND 255)),
    CHECK (profile != 'serial_rtu' OR (route_domain='station' AND address=printf('%d',CAST(address AS INTEGER))
           AND CAST(address AS INTEGER) BETWEEN 1 AND 247))
) STRICT;
CREATE UNIQUE INDEX active_route ON binding(project_id, endpoint_id, role, route_domain, address) WHERE enabled = 1;
CREATE INDEX bindings_by_device ON binding(project_id, device_id);

CREATE TABLE topology_edge (
    project_id TEXT NOT NULL,
    plane TEXT NOT NULL CHECK (plane IN ('communication','supply')),
    parent_id TEXT NOT NULL,
    child_id TEXT NOT NULL,
    port TEXT NOT NULL,
    config TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(config) AND json_type(config) = 'object'),
    PRIMARY KEY (project_id, plane, parent_id, child_id, port),
    FOREIGN KEY (project_id, parent_id) REFERENCES device(project_id, id),
    FOREIGN KEY (project_id, child_id) REFERENCES device(project_id, id),
    CHECK (parent_id != child_id)
) STRICT;

CREATE TABLE rule_revision (
    project_id TEXT NOT NULL REFERENCES project(id),
    id TEXT NOT NULL,
    algorithm TEXT NOT NULL,
    parameters TEXT NOT NULL CHECK (json_valid(parameters) AND json_type(parameters) = 'object'),
    PRIMARY KEY (project_id, id)
) STRICT;

CREATE TABLE scenario (
    project_id TEXT NOT NULL REFERENCES project(id),
    id TEXT NOT NULL,
    title TEXT NOT NULL,
    start_utc_ms INTEGER NOT NULL,
    duration_ms INTEGER NOT NULL CHECK (duration_ms > 0),
    tick_ms INTEGER NOT NULL CHECK (tick_ms > 0 AND tick_ms <= duration_ms),
    seed INTEGER NOT NULL,
    PRIMARY KEY (project_id, id)
) STRICT;

CREATE TABLE scenario_member (
    project_id TEXT NOT NULL,
    scenario_id TEXT NOT NULL,
    device_id TEXT NOT NULL,
    rule_id TEXT NOT NULL,
    PRIMARY KEY (project_id, scenario_id, device_id),
    FOREIGN KEY (project_id, scenario_id) REFERENCES scenario(project_id, id),
    FOREIGN KEY (project_id, device_id) REFERENCES device(project_id, id),
    FOREIGN KEY (project_id, rule_id) REFERENCES rule_revision(project_id, id)
) STRICT;

CREATE TABLE planned_event (
    project_id TEXT NOT NULL,
    scenario_id TEXT NOT NULL,
    seq INTEGER NOT NULL,
    device_id TEXT NOT NULL,
    at_ms INTEGER NOT NULL CHECK (at_ms >= 0),
    payload TEXT NOT NULL CHECK (json_valid(payload)),
    PRIMARY KEY (project_id, scenario_id, seq),
    FOREIGN KEY (project_id, scenario_id, device_id) REFERENCES scenario_member(project_id, scenario_id, device_id)
) STRICT;
CREATE INDEX planned_at ON planned_event(project_id, scenario_id, at_ms, seq);

CREATE TABLE run (
    id INTEGER PRIMARY KEY,
    project_id TEXT NOT NULL,
    scenario_id TEXT NOT NULL,
    engine_version TEXT NOT NULL,
    started_utc_ms INTEGER NOT NULL,
    compiled TEXT NOT NULL CHECK (json_valid(compiled) AND json_type(compiled) = 'object'),
    active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
    UNIQUE (id, project_id),
    FOREIGN KEY (project_id, scenario_id) REFERENCES scenario(project_id, id)
) STRICT;
CREATE UNIQUE INDEX one_active_run ON run(active) WHERE active = 1;

CREATE TABLE run_member (
    run_id INTEGER NOT NULL,
    project_id TEXT NOT NULL,
    device_id TEXT NOT NULL,
    spec_id TEXT NOT NULL REFERENCES spec_revision(id),
    rule_id TEXT NOT NULL,
    PRIMARY KEY (run_id, device_id),
    UNIQUE (run_id, device_id, spec_id),
    FOREIGN KEY (run_id, project_id) REFERENCES run(id, project_id),
    FOREIGN KEY (project_id, device_id) REFERENCES device(project_id, id),
    FOREIGN KEY (project_id, rule_id) REFERENCES rule_revision(project_id, id)
) STRICT;

CREATE TABLE input_event (
    run_id INTEGER NOT NULL REFERENCES run(id),
    seq INTEGER NOT NULL CHECK (seq > 0),
    request_id TEXT NOT NULL UNIQUE,
    at_ms INTEGER NOT NULL CHECK (at_ms >= 0),
    command TEXT NOT NULL,
    payload TEXT NOT NULL CHECK (json_valid(payload)),
    PRIMARY KEY (run_id, seq)
) STRICT;

CREATE TABLE checkpoint (
    run_id INTEGER NOT NULL,
    seq INTEGER NOT NULL,
    at_ms INTEGER NOT NULL CHECK (at_ms >= 0),
    state TEXT NOT NULL CHECK (json_valid(state) AND json_type(state) = 'object'),
    pending TEXT NOT NULL CHECK (json_valid(pending) AND json_type(pending) = 'array'),
    PRIMARY KEY (run_id, seq),
    FOREIGN KEY (run_id, seq) REFERENCES input_event(run_id, seq)
) STRICT;

CREATE TABLE live_point (
    run_id INTEGER NOT NULL,
    device_id TEXT NOT NULL,
    spec_id TEXT NOT NULL,
    point_key TEXT NOT NULL,
    seq INTEGER NOT NULL,
    raw INTEGER NOT NULL,
    remainder INTEGER NOT NULL CHECK (remainder BETWEEN 0 AND 3599),
    quality TEXT NOT NULL CHECK (quality IN ('ok','stale','missing','fault')),
    PRIMARY KEY (run_id, device_id, point_key),
    FOREIGN KEY (run_id, device_id, spec_id) REFERENCES run_member(run_id, device_id, spec_id),
    FOREIGN KEY (spec_id, point_key) REFERENCES point_def(spec_id, key),
    FOREIGN KEY (run_id, seq) REFERENCES checkpoint(run_id, seq)
) STRICT;

CREATE TABLE sample (
    run_id INTEGER NOT NULL,
    device_id TEXT NOT NULL,
    spec_id TEXT NOT NULL,
    point_key TEXT NOT NULL,
    at_ms INTEGER NOT NULL CHECK (at_ms >= 0),
    raw INTEGER NOT NULL,
    quality TEXT NOT NULL CHECK (quality IN ('ok','stale','missing','fault')),
    PRIMARY KEY (run_id, device_id, point_key, at_ms),
    FOREIGN KEY (run_id, device_id, spec_id) REFERENCES run_member(run_id, device_id, spec_id),
    FOREIGN KEY (spec_id, point_key) REFERENCES point_def(spec_id, key)
) STRICT, WITHOUT ROWID;
CREATE INDEX sample_retention ON sample(run_id, at_ms);

CREATE TABLE freeze (
    run_id INTEGER NOT NULL,
    device_id TEXT NOT NULL,
    period TEXT NOT NULL,
    end_ms INTEGER NOT NULL,
    values_json TEXT NOT NULL CHECK (json_valid(values_json)),
    PRIMARY KEY (run_id, device_id, period, end_ms),
    FOREIGN KEY (run_id, device_id) REFERENCES run_member(run_id, device_id)
) STRICT;

CREATE TABLE collection_job (
    project_id TEXT NOT NULL,
    id TEXT NOT NULL,
    collector_id TEXT NOT NULL,
    target_binding TEXT NOT NULL,
    interval_ms INTEGER NOT NULL CHECK (interval_ms > 0),
    stale_ms INTEGER NOT NULL CHECK (stale_ms >= interval_ms),
    retries INTEGER NOT NULL CHECK (retries BETWEEN 0 AND 10),
    PRIMARY KEY (project_id, id),
    FOREIGN KEY (project_id, collector_id) REFERENCES device(project_id, id),
    FOREIGN KEY (project_id, target_binding) REFERENCES binding(project_id, id)
) STRICT;

CREATE TABLE read_cache (
    run_id INTEGER NOT NULL,
    collector_id TEXT NOT NULL,
    source_id TEXT NOT NULL,
    point_key TEXT NOT NULL,
    captured_ms INTEGER NOT NULL,
    raw INTEGER NOT NULL,
    PRIMARY KEY (run_id, collector_id, source_id, point_key),
    FOREIGN KEY (run_id, collector_id) REFERENCES run_member(run_id, device_id),
    FOREIGN KEY (run_id, source_id) REFERENCES run_member(run_id, device_id)
) STRICT;

CREATE TABLE outbox (
    run_id INTEGER NOT NULL,
    collector_id TEXT NOT NULL,
    sample_id TEXT NOT NULL,
    payload BLOB NOT NULL,
    state TEXT NOT NULL CHECK (state IN ('queued','in_flight','ack','review')),
    next_try_ms INTEGER NOT NULL,
    PRIMARY KEY (run_id, collector_id, sample_id),
    FOREIGN KEY (run_id, collector_id) REFERENCES run_member(run_id, device_id)
) STRICT;
CREATE INDEX pending_outbox ON outbox(run_id, next_try_ms) WHERE state = 'queued';

CREATE TABLE alarm (
    id INTEGER PRIMARY KEY,
    run_id INTEGER NOT NULL,
    device_id TEXT NOT NULL,
    code TEXT NOT NULL,
    raised_ms INTEGER NOT NULL,
    cleared_ms INTEGER CHECK (cleared_ms >= raised_ms),
    FOREIGN KEY (run_id, device_id) REFERENCES run_member(run_id, device_id)
) STRICT;

CREATE TABLE packet_log (
    id INTEGER PRIMARY KEY,
    run_id INTEGER NOT NULL REFERENCES run(id),
    trace_id TEXT NOT NULL,
    at_ms INTEGER NOT NULL,
    direction TEXT NOT NULL CHECK (direction IN ('rx','tx')),
    preview BLOB NOT NULL CHECK (length(preview) <= 4096)
) STRICT;
CREATE INDEX trace_packet ON packet_log(run_id, trace_id, id);

CREATE TABLE audit_log (
    id INTEGER PRIMARY KEY,
    request_id TEXT NOT NULL,
    event TEXT NOT NULL,
    real_utc_ms INTEGER NOT NULL,
    revision INTEGER NOT NULL,
    detail TEXT NOT NULL CHECK (json_valid(detail))
) STRICT;

CREATE TRIGGER forbid_spec_bypass BEFORE INSERT ON spec_revision WHEN NEW.state != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_NOT_DRAFT'); END;
CREATE TRIGGER publish_spec BEFORE UPDATE OF state ON spec_revision
WHEN NEW.state='published' AND NOT EXISTS (SELECT 1 FROM point_def WHERE spec_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'SPEC_EMPTY'); END;
CREATE TRIGGER protect_model BEFORE UPDATE ON model
WHEN EXISTS (SELECT 1 FROM spec_revision WHERE model_id=OLD.id AND state!='draft')
BEGIN SELECT RAISE(ABORT,'MODEL_LOCKED'); END;
CREATE TRIGGER protect_kind BEFORE UPDATE ON device_kind
WHEN EXISTS (SELECT 1 FROM model JOIN spec_revision ON model_id=model.id WHERE model.kind=OLD.code AND state!='draft')
BEGIN SELECT RAISE(ABORT,'KIND_LOCKED'); END;
CREATE TRIGGER immutable_spec BEFORE UPDATE OF id, model_id, ordinal, firmware_version, ratings ON spec_revision
WHEN OLD.state != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_LOCKED'); END;
CREATE TRIGGER transition_spec BEFORE UPDATE OF state ON spec_revision
WHEN NOT ((OLD.state = 'draft' AND NEW.state = 'published') OR (OLD.state = 'published' AND NEW.state = 'retired'))
BEGIN SELECT RAISE(ABORT,'SPEC_STATE'); END;
CREATE TRIGGER retain_spec BEFORE DELETE ON spec_revision WHEN OLD.state != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_LOCKED'); END;
CREATE TRIGGER insert_point BEFORE INSERT ON point_def
WHEN (SELECT state FROM spec_revision WHERE id=NEW.spec_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_LOCKED'); END;
CREATE TRIGGER update_point BEFORE UPDATE ON point_def
WHEN OLD.spec_id != NEW.spec_id OR (SELECT state FROM spec_revision WHERE id=OLD.spec_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_LOCKED'); END;
CREATE TRIGGER delete_point BEFORE DELETE ON point_def
WHEN (SELECT state FROM spec_revision WHERE id=OLD.spec_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_LOCKED'); END;
CREATE TRIGGER insert_photo BEFORE INSERT ON spec_asset
WHEN (SELECT state FROM spec_revision WHERE id=NEW.spec_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_LOCKED'); END;
CREATE TRIGGER update_photo BEFORE UPDATE ON spec_asset
WHEN OLD.spec_id != NEW.spec_id OR (SELECT state FROM spec_revision WHERE id=OLD.spec_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_LOCKED'); END;
CREATE TRIGGER delete_photo BEFORE DELETE ON spec_asset
WHEN (SELECT state FROM spec_revision WHERE id=OLD.spec_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'SPEC_LOCKED'); END;
CREATE TRIGGER protect_asset BEFORE UPDATE ON asset
BEGIN SELECT RAISE(ABORT,'ASSET_IMMUTABLE'); END;
CREATE TRIGGER protect_firmware BEFORE UPDATE ON firmware
BEGIN SELECT RAISE(ABORT,'FIRMWARE_IMMUTABLE'); END;
CREATE TRIGGER protect_rule BEFORE UPDATE ON rule_revision
BEGIN SELECT RAISE(ABORT,'RULE_IMMUTABLE'); END;
CREATE TRIGGER protect_plugin BEFORE UPDATE ON plugin_package
BEGIN SELECT RAISE(ABORT,'PLUGIN_IMMUTABLE'); END;
CREATE TRIGGER create_instance BEFORE INSERT ON device
WHEN (SELECT state FROM spec_revision WHERE id=NEW.spec_id) != 'published'
BEGIN SELECT RAISE(ABORT,'SPEC_UNPUBLISHED'); END;
CREATE TRIGGER change_spec BEFORE UPDATE OF spec_id ON device
WHEN (SELECT state FROM spec_revision WHERE id=NEW.spec_id) != 'published'
BEGIN SELECT RAISE(ABORT,'SPEC_UNPUBLISHED'); END;
CREATE TRIGGER require_mapping_draft BEFORE INSERT ON mapping_revision WHEN NEW.state != 'draft'
BEGIN SELECT RAISE(ABORT,'MAP_NOT_DRAFT'); END;
CREATE TRIGGER publish_map BEFORE UPDATE OF state ON mapping_revision WHEN NEW.state='published' AND (
    NOT EXISTS (SELECT 1 FROM spec_revision WHERE id=NEW.spec_id AND state='published') OR
    NOT EXISTS (SELECT 1 FROM mapping_entry WHERE mapping_id=OLD.id) OR
    NOT EXISTS (SELECT 1 FROM plugin_package AS package, json_each(package.manifest,'$.profiles') AS profile
        WHERE package.plugin_id=NEW.plugin_id AND package.version=NEW.version AND package.api_major=1
        AND package.runtime!='template' AND profile.value=NEW.profile))
BEGIN SELECT RAISE(ABORT,'MAP_INCOMPLETE'); END;
CREATE TRIGGER retire_mapping BEFORE UPDATE OF state ON mapping_revision
WHEN NEW.state='retired' AND EXISTS (SELECT 1 FROM binding WHERE mapping_id=OLD.id AND enabled=1)
BEGIN SELECT RAISE(ABORT,'MAP_IN_USE'); END;
CREATE TRIGGER change_map BEFORE UPDATE OF id,spec_id,plugin_id,version,profile ON mapping_revision WHEN OLD.state != 'draft'
BEGIN SELECT RAISE(ABORT,'MAP_LOCKED'); END;
CREATE TRIGGER transition_map BEFORE UPDATE OF state ON mapping_revision
WHEN NOT ((OLD.state='draft' AND NEW.state='published') OR (OLD.state='published' AND NEW.state='retired'))
BEGIN SELECT RAISE(ABORT,'MAP_STATE'); END;
CREATE TRIGGER retain_map BEFORE DELETE ON mapping_revision WHEN OLD.state != 'draft'
BEGIN SELECT RAISE(ABORT,'MAP_LOCKED'); END;
CREATE TRIGGER add_entry BEFORE INSERT ON mapping_entry
WHEN (SELECT state FROM mapping_revision WHERE id=NEW.mapping_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'MAP_LOCKED'); END;
CREATE TRIGGER change_entry BEFORE UPDATE ON mapping_entry
WHEN OLD.mapping_id != NEW.mapping_id OR (SELECT state FROM mapping_revision WHERE id=OLD.mapping_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'MAP_LOCKED'); END;
CREATE TRIGGER remove_entry BEFORE DELETE ON mapping_entry
WHEN (SELECT state FROM mapping_revision WHERE id=OLD.mapping_id) != 'draft'
BEGIN SELECT RAISE(ABORT,'MAP_LOCKED'); END;
CREATE TRIGGER add_binding BEFORE INSERT ON binding WHEN NEW.enabled=1 AND
    NOT EXISTS (SELECT 1 FROM mapping_revision AS mapping JOIN plugin_package AS plugin
        ON plugin.plugin_id=mapping.plugin_id AND plugin.version=mapping.version
        WHERE mapping.id=NEW.mapping_id AND mapping.state='published' AND plugin.runtime!='template' AND plugin.api_major=1)
BEGIN SELECT RAISE(ABORT,'MAP_UNAVAILABLE'); END;
CREATE TRIGGER activate_binding BEFORE UPDATE ON binding WHEN NEW.enabled=1 AND
    NOT EXISTS (SELECT 1 FROM mapping_revision AS mapping JOIN plugin_package AS plugin
        ON plugin.plugin_id=mapping.plugin_id AND plugin.version=mapping.version
        WHERE mapping.id=NEW.mapping_id AND mapping.state='published' AND plugin.runtime!='template' AND plugin.api_major=1)
BEGIN SELECT RAISE(ABORT,'MAP_UNAVAILABLE'); END;
CREATE TRIGGER immutable_edge BEFORE UPDATE ON topology_edge
BEGIN SELECT RAISE(ABORT,'REPLACE_EDGE_IN_TRANSACTION'); END;
CREATE TRIGGER event_start BEFORE INSERT ON planned_event
WHEN NEW.at_ms > (SELECT duration_ms FROM scenario WHERE project_id=NEW.project_id AND id=NEW.scenario_id)
BEGIN SELECT RAISE(ABORT,'EVENT_OUT_OF_RANGE'); END;
CREATE TRIGGER event_move BEFORE UPDATE ON planned_event
WHEN NEW.at_ms > (SELECT duration_ms FROM scenario WHERE project_id=NEW.project_id AND id=NEW.scenario_id)
BEGIN SELECT RAISE(ABORT,'EVENT_OUT_OF_RANGE'); END;
CREATE TRIGGER scenario_shrink BEFORE UPDATE OF duration_ms ON scenario
WHEN EXISTS (SELECT 1 FROM planned_event WHERE project_id=OLD.project_id AND scenario_id=OLD.id AND at_ms>NEW.duration_ms)
BEGIN SELECT RAISE(ABORT,'EVENT_OUT_OF_RANGE'); END;
CREATE TRIGGER check_cycle BEFORE INSERT ON topology_edge
WHEN EXISTS (
    WITH RECURSIVE descendants(id) AS (
        SELECT NEW.child_id
        UNION
        SELECT edge.child_id FROM topology_edge AS edge JOIN descendants ON edge.parent_id=descendants.id
        WHERE edge.project_id=NEW.project_id AND edge.plane=NEW.plane
    ) SELECT 1 FROM descendants WHERE id=NEW.parent_id
)
BEGIN SELECT RAISE(ABORT,'TOPOLOGY_CYCLE'); END;

INSERT INTO schema_migration VALUES (1, unixepoch() * 1000, 'workspace');
INSERT INTO workspace (singleton, created_ms) VALUES (1, unixepoch() * 1000);
PRAGMA user_version = 1;
COMMIT;
