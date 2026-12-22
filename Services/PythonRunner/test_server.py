import tempfile, unittest, uuid
from pathlib import Path
from server import Queue, docker_command, handler
from http.server import ThreadingHTTPServer
import threading, urllib.request, urllib.error, json
class QueueTests(unittest.TestCase):
    def test_queue_and_restart(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/"jobs.db"; q=Queue(p); j=uuid.uuid4().hex
            self.assertEqual(q.submit("print(42)",j)["state"],"queued")
            self.assertEqual(q.submit("print(999)",j)["id"],j)
            self.assertEqual(q.claim()["code"],"print(42)")
            self.assertEqual(Queue(p).get(j)["state"],"interrupted")
            self.assertTrue(q.delete(j))
    def test_delay_and_restart(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as d, patch("server.time.time") as clock:
            clock.return_value = 1000
            p = Path(d)/"jobs.db"
            q = Queue(p)
            late, now = uuid.uuid4().hex, uuid.uuid4().hex
            self.assertEqual(q.submit("pass", late, 120)["not_before"], 1120)
            q.submit("pass", now)
            self.assertEqual(q.claim()["id"], now)
            q = Queue(p)
            self.assertIsNone(q.claim())
            clock.return_value = 1120
            self.assertEqual(q.claim()["id"], late)
            self.assertIsNone(q.claim())
            for bad in [-1, True, 604801, 1.5]:
                with self.assertRaises(ValueError): q.submit("pass", uuid.uuid4().hex, bad)
    def test_cancel(self):
        with tempfile.TemporaryDirectory() as d:
            q=Queue(Path(d)/"j.db"); j=uuid.uuid4().hex
            q.submit("print(1)",j); q.claim();q.cancel(j)
            q.finish(j,"succeeded","1",0)
            self.assertEqual(q.get(j)["state"],"cancelled")
    def test_http_auth_and_job_lifecycle(self):
        with tempfile.TemporaryDirectory() as d:
            q=Queue(Path(d)/"j.db"); token="a"*64
            service=ThreadingHTTPServer(("127.0.0.1",0),handler(q,token,True))
            thread=threading.Thread(target=service.serve_forever,daemon=True); thread.start()
            base="http://127.0.0.1:"+str(service.server_address[1])+"/v1/"
            def send(path,method="GET",data=None,authorized=True):
                headers={"Authorization":"Bearer "+token} if authorized else {}
                req=urllib.request.Request(base+path,data=None if data is None else json.dumps(data).encode(),headers=headers,method=method)
                with urllib.request.urlopen(req,timeout=2) as r: return json.load(r)
            try:
                with self.assertRaises(urllib.error.HTTPError) as e: send("health",authorized=False)
                self.assertEqual(e.exception.code,401)
                self.assertTrue(send("health")["ready"])
                delayed = {"request_id":uuid.uuid4().hex, "code":"pass", "delay_seconds":"60"}
                self.assertGreater(send("scheduled","POST",delayed)["not_before"], 0)
                self.assertIsNone(q.claim())
                with self.assertRaises(urllib.error.HTTPError): send("jobs","POST",delayed)
                self.assertEqual(send("jobs/"+delayed["request_id"]+"/cancel","POST")["state"],"cancelled")
                j=uuid.uuid4().hex
                self.assertEqual(send("jobs","POST",{"code":"print(42)","request_id":j})["state"],"queued")
                self.assertEqual(send("jobs/"+j)["id"],j)
                self.assertEqual(send("jobs/"+j+"/cancel","POST")["state"],"cancelled")
                self.assertTrue(send("jobs/"+j,"DELETE")["deleted"])
            finally:
                service.shutdown(); service.server_close(); thread.join()
    def test_sandbox_command(self):
        a=docker_command(uuid.uuid4().hex)
        for x in ["--network=none","--read-only","--cap-drop=ALL","--security-opt=no-new-privileges=true","--user=65534:65534","--pull=never","--pids-limit=32"]:
            self.assertIn(x,a)
        self.assertNotIn("--privileged",a)
        self.assertNotIn("-v",a)
        self.assertNotIn("--mount",a)
if __name__=="__main__": unittest.main()
