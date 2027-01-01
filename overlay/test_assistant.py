import json, unittest, subprocess, threading, copy
from unittest.mock import patch
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import assistant as a

def plan(steps):
    return json.dumps(dict(reply='测试',steps=steps))

class Fake:
    def __init__(self):
        self.p=dict(id='p',canvas={'width':640,'height':480},active_layer_id='l',
                    layers=[dict(id='l',name='photo',kind='pixel',visible=True,opacity=1)])
        self.calls=[]
    def __call__(self,name,**kwargs):
        self.calls.append((name,kwargs))
        if name=='list_projects':
            return dict(projects=[dict(id='p',has_document=True,active=True)])
        assert kwargs['project_id']=='p'
        if name=='preview':
            return 'YQ=='
        if name=='add_adjustment':
            self.p['layers'].append(dict(id=str(len(self.p['layers'])),kind='adjustment'))
        return copy.deepcopy(self.p)

class Tests(unittest.TestCase):
    def setUp(self):
        self.f=Fake()
        self.ai=a.Assistant(self.f)
        self.req=dict(action='plan',project='p',mode='codex',text='提亮')
    def prepare(self,steps):
        with patch('assistant.codex',return_value=plan(steps)):
            return dict(action='apply',project='p',ticket=self.ai.handle(self.req)['ticket'])
    def test_confirm(self):
        apply=self.prepare([dict(op='exposure',value=0.3)])
        self.assertEqual([n for n,_ in self.f.calls],['list_projects','get_project'])
        self.ai.handle(apply)
        self.assertEqual(self.f.calls[-1],('set_adjustment',dict(project_id='p',layer_id='1',
            settings=dict(exposureSettings=dict(exposure=0.3)))))
        with self.assertRaises(ValueError): self.ai.handle(apply)
    def test_tab(self):
        with self.assertRaises(ValueError): self.ai.handle(dict(self.req,project='q'))
    def test_stale(self):
        apply=self.prepare([dict(op='mono')])
        self.f.p['layers'][0]['name']='changed'
        with self.assertRaises(ValueError): self.ai.handle(apply)
    def test_block(self):
        for bad in [dict(op='delete_layer'),dict(op='exposure',value=True),dict(op='blur',value=900),
                    dict(op='opacity',value=0,layer_id='bad')]:
            with self.assertRaises(ValueError): self.prepare([bad])
    def test_edits(self):
        for step in [dict(op='text',text='hello',color='#123456',font_size=24,x=10,y=10),
                     dict(op='mono'),dict(op='invert'),dict(op='opacity',layer_id='l',value=.2),
                     dict(op='visible',layer_id='l',value=False),dict(op='blur',value=2),
                     dict(op='grain',value=20),dict(op='warmth',value=10)]:
            self.setUp()
            self.ai.handle(self.prepare([step]))
            self.assertIn(self.f.calls[-1][0],['add_text','add_adjustment','edit_layer','set_adjustment'])
    def test_preview(self):
        with patch('assistant.codex',return_value=plan([])) as c:
            self.ai.handle(dict(self.req,vision=True))
            self.assertEqual(c.call_args[0][1],'YQ==')
    def test_protocol(self):
        def run(cmd,**kw):
            rpc=[json.loads(s) for s in kw['input'].splitlines()]
            self.assertEqual(rpc[-1]['params']['name'],'list_projects')
            return subprocess.CompletedProcess(cmd,0,stdout=a.encode(dict(result=dict(structuredContent={'projects':[]}))))
        with patch('assistant.subprocess.run',run):
            self.assertEqual(a.MCP(Path('/demo.app'))('list_projects'),{'projects':[]})
    def test_cli(self):
        def run(cmd,**kw):
            if 'login' in cmd:
                return subprocess.CompletedProcess(cmd,0,stdout=b'',stderr=b'Logged in using ChatGPT')
            self.assertIn('read-only',cmd)
            self.assertNotIn('OPENAI_API_KEY',kw['env'])
            self.assertEqual(Path(cmd[cmd.index('-i')+1]).read_bytes(),b'a')
            Path(cmd[cmd.index('-o')+1]).write_text(plan([]))
            return subprocess.CompletedProcess(cmd,0)
        with patch('assistant.shutil.which',return_value='codex'),patch('assistant.subprocess.run',run):
            self.assertEqual(a.codex('test','YQ==',''),plan([]))
    def test_https(self):
        with self.assertRaises(ValueError): a.api('x',None,'x','http://example.com','')
    def test_api(self):
        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                self.server.data=(self.path,self.headers.get('Authorization'),
                                  json.loads(self.rfile.read(int(self.headers['Content-Length']))))
                self.send_response(200)
                self.end_headers()
                self.wfile.write(a.encode(dict(choices=[dict(message=dict(content=plan([])))])))
        with HTTPServer(('127.0.0.1',0),Handler) as srv:
            threading.Thread(target=srv.handle_request,daemon=True).start()
            result=a.api('demo','YQ==','m','http://127.0.0.1:%d/v1'%srv.server_port,'mock')
            self.assertEqual(result,plan([]))
            self.assertEqual(srv.data[:2],('/v1/chat/completions','Bearer mock'))
            self.assertEqual(srv.data[2]['model'],'m')

if __name__=='__main__':
    unittest.main()
