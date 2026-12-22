"""Single-user Slayer computation service. Run behind TLS/private VPN, not public HTTP."""
import hmac
import json
import os
import re
import secrets
import sqlite3
import subprocess
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

MAX_CODE = 32768
MAX_OUTPUT = 65536
MAX_JOBS = 200
TIMEOUT = 90
IMAGE = "python:3.12-slim"
ID_RE = re.compile(r"^[0-9a-f]{32}$")
TERMINAL = {"succeeded", "failed", "cancelled", "interrupted", "timed_out"}

class Queue:
    def __init__(self, path):
        self.path = str(path)
        self.lock = threading.RLock()
        with self.db() as db:
            db.execute("""CREATE TABLE IF NOT EXISTS jobs(
            id TEXT PRIMARY KEY, code TEXT NOT NULL, state TEXT NOT NULL,
            created REAL NOT NULL, updated REAL NOT NULL, output TEXT NOT NULL DEFAULT '',
            exit_code INTEGER)""")
            if "not_before" not in {row[1] for row in db.execute("PRAGMA table_info(jobs)")}:
                db.execute("ALTER TABLE jobs ADD COLUMN not_before REAL NOT NULL DEFAULT 0")
            db.execute("UPDATE jobs SET state='interrupted',code='',updated=? WHERE state='running'", (time.time(),))
    def db(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.row_factory = sqlite3.Row
        return db
    def submit(self, code, job_id, delay=0):
        if type(delay) is not int or not 0 <= delay <= 604800:
            raise ValueError("delay out of range")
        if not isinstance(code,str) or not code.strip() or len(code.encode()) > MAX_CODE:
            raise ValueError("code must be 1–32768 UTF-8 bytes")
        if not isinstance(job_id,str) or not ID_RE.fullmatch(job_id):
            raise ValueError("invalid request id")
        now = time.time()
        with self.lock, self.db() as db:
            existing = db.execute("SELECT id FROM jobs WHERE id=?", (job_id,)).fetchone()
            if existing:
                return self.get(job_id)
            # Bounded storage; don't silently delete job status: owner clears terminal results.
            if db.execute("SELECT count(*) FROM jobs").fetchone()[0] >= MAX_JOBS:
                raise ValueError("job limit reached; delete completed results")
            db.execute("INSERT INTO jobs(id,code,state,created,updated,not_before) VALUES(?,?,'queued',?,?,?)", (job_id,code,now,now,now+delay if delay else 0))
        return self.get(job_id)
    def get(self, job_id):
        with self.db() as db:
            row = db.execute("SELECT id,state,created,updated,not_before,output,exit_code FROM jobs WHERE id=?", (job_id,)).fetchone()
            return dict(row) if row else None
    def list(self):
        with self.db() as db:
            return [dict(r) for r in db.execute("SELECT id,state,created,updated,not_before,exit_code FROM jobs ORDER BY created DESC LIMIT 200")]
    def claim(self):
        with self.lock, self.db() as db:
            r = db.execute("SELECT id,code FROM jobs WHERE state='queued' AND not_before<=? ORDER BY created LIMIT 1",(time.time(),)).fetchone()
            if not r:
                return None
            db.execute("UPDATE jobs SET state='running',updated=? WHERE id=?", (time.time(),r["id"]))
            return dict(r)
    def finish(self, job_id, state, output, exit_code=None):
        with self.lock, self.db() as db:
            db.execute("UPDATE jobs SET state=?,output=?,exit_code=?,updated=?,code='' WHERE id=? AND state='running'",
                       (state,output,exit_code,time.time(),job_id))
    def cancel(self, job_id):
        with self.lock, self.db() as db:
            db.execute("UPDATE jobs SET state='cancelled',code='',updated=? WHERE id=? AND state IN ('queued','running')", (time.time(),job_id))
        return self.get(job_id)
    def delete(self, job_id):
        with self.lock, self.db() as db:
            return db.execute("DELETE FROM jobs WHERE id=? AND state IN ('succeeded','failed','cancelled','interrupted','timed_out')", (job_id,)).rowcount == 1

def docker_command(job_id):
    if not ID_RE.fullmatch(job_id):
        raise ValueError("invalid id")
    return ["docker","run","--rm","--pull=never","--name","slayer-job-"+job_id,
            "--label","com.slayer.runner=true","--network=none","--read-only",
            "--cap-drop=ALL","--security-opt=no-new-privileges=true","--user=65534:65534",
            "--memory=256m","--memory-swap=256m","--cpus=1","--pids-limit=32",
            "--ulimit","nofile=64:64","--tmpfs","/tmp:rw,noexec,nosuid,nodev,size=32m",
            "--workdir","/tmp","--log-driver=none","-i",IMAGE,"python","-I","-B","-u","-"]

def remove_container(job_id):
    try:
        subprocess.run(["docker","rm","-f","slayer-job-"+job_id],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=8,check=False)
    except (OSError,subprocess.TimeoutExpired):
        pass

def execute(queue, job):
    job_id = job["id"]
    if queue.get(job_id)["state"] != "running":
        return
    p = None
    output = bytearray()
    overflow = threading.Event()
    try:
        p = subprocess.Popen(docker_command(job_id), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        def read_output():
            while True:
                chunk = p.stdout.read(4096)
                if not chunk:
                    break
                left = MAX_OUTPUT-len(output)
                output.extend(chunk[:max(0,left)])
                if len(chunk)>left:
                    overflow.set()
                    break
        def send_code():
            try:
                p.stdin.write(job["code"].encode())
                p.stdin.close()
            except (OSError,ValueError):
                pass
        read = threading.Thread(target=read_output,daemon=True)
        read.start()
        threading.Thread(target=send_code,daemon=True).start()
        deadline = time.monotonic()+TIMEOUT
        state = "failed"
        while True:
            if queue.get(job_id)["state"] != "running":
                state = "cancelled"; break
            if overflow.is_set():
                state = "failed"; break
            if time.monotonic() >= deadline:
                state = "timed_out"; break
            if p.poll() is not None:
                state = "succeeded" if p.returncode == 0 else "failed"; break
            time.sleep(.15)
        if p.poll() is None:
            remove_container(job_id)
            p.kill()
        p.wait(timeout=5)
        read.join(timeout=2)
        if overflow.is_set():
            state = "failed"
            output.extend(b"\n[output limit reached]")
        queue.finish(job_id,state,output.decode("utf-8","replace"),p.returncode)
    except Exception as e:
        queue.finish(job_id,"failed","Runner error: "+type(e).__name__)
    finally:
        if p is not None and p.poll() is None:
            p.kill()
        remove_container(job_id)

def worker(queue):
    while True:
        job = queue.claim()
        if job:
            execute(queue,job)
        else:
            time.sleep(.5)

def handler(queue, token, ready):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self,*args):
            pass
        def send_json(self,status,data):
            raw=json.dumps(data,ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type","application/json; charset=utf-8")
            self.send_header("Cache-Control","no-store")
            self.send_header("Content-Length",str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)
        def route(self, method):
            self.connection.settimeout(10)
            if not hmac.compare_digest(self.headers.get("Authorization","").encode("utf-8"),("Bearer "+token).encode("ascii")):
                return self.send_json(401,{"error":"unauthorized"})
            path=self.path.split("?",1)[0].rstrip("/")
            if path=="/v1/health" and method=="GET":
                return self.send_json(200,{"ready":ready,"protocol":1,"timeout_seconds":TIMEOUT})
            if path=="/v1/jobs" or (path=="/v1/scheduled" and method=="POST"):
                if method=="GET":
                    return self.send_json(200,{"jobs":queue.list()})
                if method=="POST":
                    if not ready:
                        return self.send_json(503,{"error":"Docker sandbox unavailable"})
                    try:
                        length=int(self.headers.get("Content-Length","0"))
                        if not 0<length<=MAX_CODE*6+1024:
                            raise ValueError("invalid body length")
                        data=json.loads(self.rfile.read(length))
                        if not isinstance(data,dict):
                            raise ValueError("expected JSON object")
                        delay = 0
                        if path == "/v1/scheduled":
                            raw = data.get("delay_seconds")
                            if not isinstance(raw, str) or not re.fullmatch(r"[1-9][0-9]{0,5}", raw):
                                raise ValueError("invalid delay")
                            delay = int(raw)
                        elif "delay_seconds" in data:
                            raise ValueError("use /scheduled")
                        return self.send_json(202,queue.submit(data.get("code"),data.get("request_id"),delay))
                    except (ValueError,UnicodeError):
                        return self.send_json(400,{"error":"invalid input or queue limit"})
            match=re.fullmatch(r"/v1/jobs/([0-9a-f]{32})(/cancel)?",path)
            if match:
                job_id,sub=match.groups()
                result = None
                if method=="GET" and not sub:
                    result=queue.get(job_id)
                elif method=="POST" and sub:
                    result=queue.cancel(job_id)
                elif method=="DELETE" and not sub:
                    return self.send_json(200 if queue.delete(job_id) else 409,{"deleted":queue.get(job_id) is None})
                if result is not None:
                    return self.send_json(200,result)
            return self.send_json(404,{"error":"not found"})
        def do_GET(self): self.route("GET")
        def do_POST(self): self.route("POST")
        def do_DELETE(self): self.route("DELETE")
    return Handler

def main():
    token=os.environ.get("SLAYER_RUNNER_TOKEN","")
    if len(token)<32 or not token.isascii():
        raise SystemExit("Set SLAYER_RUNNER_TOKEN to a random ASCII secret (32+ chars).")
    os.umask(0o077)
    path=Path(os.environ.get("SLAYER_RUNNER_DB","runner.db")).expanduser()
    path.parent.mkdir(parents=True,exist_ok=True)
    # This service is intentionally single-process/one-worker; bind loopback only.
    try:
        subprocess.run(["docker","image","inspect",IMAGE],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=10)
        ready=True
    except (OSError,subprocess.SubprocessError):
        ready=False
    queue=Queue(path)
    if ready:
        # clear leftover containers from interrupted jobs (only our label).
        old=subprocess.check_output(["docker","ps","-aq","--filter","label=com.slayer.runner=true"],timeout=10,text=True).split()
        for cid in old:
            subprocess.run(["docker","rm","-f",cid],timeout=10,check=True,stdout=subprocess.DEVNULL)
        threading.Thread(target=worker,args=(queue,),daemon=True).start()
    server=ThreadingHTTPServer(("127.0.0.1",int(os.environ.get("PORT","8765"))),handler(queue,token,ready))
    server.serve_forever()

if __name__=="__main__":
    main()
