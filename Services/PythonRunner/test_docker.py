import os, tempfile, unittest, uuid
from pathlib import Path
from server import Queue, execute

@unittest.skipUnless(os.environ.get("SLAYER_DOCKER_TEST")=="1","Docker integration opt-in")
class DockerTests(unittest.TestCase):
    def test_real_python(self):
        with tempfile.TemporaryDirectory() as d:
            q=Queue(Path(d)/"jobs.db"); j=uuid.uuid4().hex
            q.submit("import os, statistics\nprint(statistics.mean([1,2,3]))\nprint(os.getuid())\nprint(open('/proc/net/route').read())",j)
            execute(q,q.claim())
            r=q.get(j)
            self.assertEqual(r["state"],"succeeded",r)
            lines=r["output"].splitlines()
            self.assertEqual(lines[:2],["2","65534"])
            self.assertEqual(len([l for l in lines[3:] if l.strip()]),0)
if __name__=="__main__": unittest.main()
