import sys, os, subprocess
from pathlib import Path
from assistant import launch
os.environ['PATH'] = os.pathsep.join([os.environ.get('PATH',''), '/opt/homebrew/bin', '/usr/local/bin',
    '/Applications/Codex.app/Contents/Resources', '/Applications/ChatGPT.app/Contents/Resources',
    str(Path.home()/'.local/bin'), str(Path.home()/'.npm-global/bin')])
app=Path(sys.executable).resolve().parents[1]/'Helpers/Compositor.app'
import certifi
os.environ.setdefault("SSL_CERT_FILE", certifi.where())
if '--self-test' in sys.argv:
    from assistant import MCP
    import json
    result=subprocess.run([str(app/'Contents/MacOS/compositor-mcp')],input=b'{"jsonrpc":"2.0","id":1,"method":"tools/list"}\n',capture_output=True,check=True)
    assert 'preview' in [x['name'] for x in json.loads(result.stdout)['result']['tools']]
else:
    launch(app)
