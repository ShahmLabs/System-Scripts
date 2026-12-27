r"""
Summary: Start the local documentation endpoint.
Description: Start the local documentation endpoint. The expected result is loopback listener and service.log.
Name: StartDocsMcpServer.pyw
Component: TaskLaunchers
Maintainer: HomeLab
Execution: Scheduled
Trigger: \HomeLab\AI\StartDocsMCPServer
Parameters: None
Dependencies: Python and Node.js
Permissions: Configured task principal
Inputs: Python and Node.js and caller environment
Outputs: Loopback listener and service.log
Logging: Task Scheduler history and worker output
ExitCodes: Check host status and worker diagnostics
SideEffects: Loopback listener and service.log
Recovery: Inspect the last run and restore the previous script before retrying.
Example: Inspect StartDocsMcpServer.pyw before use through \HomeLab\AI\StartDocsMCPServer.
"""
import os
import subprocess
from pathlib import Path


entry = Path(os.environ["APPDATA"]) / "npm/node_modules/@arabold/docs-mcp-server/dist/index.js"
node = Path(os.environ["ProgramFiles"]) / "nodejs/node.exe"
log_dir = Path(os.environ["LOCALAPPDATA"]) / "DocsMcpServer/background"
log_dir.mkdir(parents=True, exist_ok=True)

with (log_dir / "service.log").open("wb") as log:
    result = subprocess.run(
        [node, entry, "server", "--protocol", "http", "--host", "127.0.0.1",
         "--port", "6280", "--no-telemetry", "--no-logo"],
        stdin=subprocess.DEVNULL,
        stdout=log,
        stderr=subprocess.STDOUT,
        creationflags=subprocess.CREATE_NO_WINDOW,
    )

raise SystemExit(result.returncode or 1)
