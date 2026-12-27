// Read local monitor counts using the read-only SQLite connection.
// Name: kuma-counts
// Component: DynamicIslandStatus
// Maintainer: HomeLab
// Execution: Node.js
// Trigger: PublishKumaInventory
// Parameters: None
// Dependencies: Node SQLite in Kuma
// Permissions: Existing scheduled account
// Inputs: Monitor and heartbeat records
// Outputs: DIKUMA1 counts on standard output
// Logging: Publisher result or task history
// ExitCodes: See task result and published state
// SideEffects: Refreshes local status without changing monitored services
// Recovery: Restore the previous publisher and verify its task path
'use strict';
// Node 22 built-in SQLite. Read-only connection; never modify Kuma data.
let db;
try {
  const { DatabaseSync } = require('node:sqlite');
  db = new DatabaseSync('/app/data/kuma.db', {readOnly:true, timeout:2000});
  db.exec('PRAGMA query_only=ON; PRAGMA busy_timeout=2000');
  const rows = db.prepare(`SELECT m.id,m.active,m.type,(SELECT h.status FROM heartbeat h WHERE h.monitor_id=m.id ORDER BY h.id DESC LIMIT 1) AS status FROM monitor m`).all();
  const c=[0,0,0,0,0,0];
  for (const m of rows) {
    if (m.type === 'group') continue;
    if (m.active === 0) c[4]++;
    else if (m.active !== 1) c[5]++;
    else { const ix={0:1,1:0,2:2,3:3}[m.status]; c[ix === undefined ? 5 : ix]++; }
  }
  db.close(); db=undefined;
  console.log('DIKUMA1 '+c.join(' '));
} catch(e) {
  console.error('Kuma read-only inventory failed: '+(e.code || e.name));
  process.exitCode=1;
} finally { if(db) db.close(); }
