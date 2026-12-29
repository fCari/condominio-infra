"""Mock de Bedrock Agent / Agent Runtime para desarrollo local.

Implementa lo justo de la API REST-JSON que usa el SDK de Go:
  POST /retrieveAndGenerate
  PUT  /knowledgebases/{kb}/datasources/{ds}/ingestionjobs/        (StartIngestionJob)
  POST /knowledgebases/{kb}/datasources/{ds}/ingestionjobs/        (ListIngestionJobs)
  GET  /knowledgebases/{kb}/datasources/{ds}/ingestionjobs/{id}    (GetIngestionJob)

Comportamiento fiel a Bedrock: el índice es una *foto* del bucket tomada cuando
termina un job de ingesta. Subir un documento NO cambia las respuestas hasta
sincronizar. Búsqueda por palabras clave (sin embeddings).
"""
import io, json, os, re, threading, time, unicodedata, uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import boto3
from botocore.config import Config

BUCKET = os.environ.get("DOCS_BUCKET", "condo-docs-local")
PREFIX = "docs/vigentes/"
DELAY = float(os.environ.get("MOCK_JOB_DELAY", "3"))
KB = os.environ.get("BEDROCK_KB_ID", "MOCKKB0001")
DS = os.environ.get("BEDROCK_DS_ID", "MOCKDS0001")

s3 = boto3.client(
    "s3",
    endpoint_url=os.environ.get("S3_ENDPOINT", "http://localstack:4566"),
    region_name=os.environ.get("AWS_REGION", "us-east-1"),
    config=Config(s3={"addressing_style": "path"}),
)

lock = threading.Lock()
index = {}      # file -> {"etag": str, "paragraphs": [str]}
jobs = {}       # id -> dict
sessions = {}   # sessionId -> última pregunta

STOP = set("de la el los las un una unos unas y o en a al del por para con sin que es son se mi su sus lo le les puedo puede pueden hay hasta como cual cuales donde cuando qué que quien este esta estos estas ser estar tengo tiene tener hacer hago ante hora horas recibir".split())
NO_INFO = "No tengo información sobre eso en los documentos del condominio. Te recomiendo consultar directamente con la administración."


def norm(t):
    t = unicodedata.normalize("NFD", t.lower())
    return "".join(c for c in t if unicodedata.category(c) != "Mn")


SYN = {"mudar": "mudanza", "repar": "reparacion", "perro": "mascota", "gato": "mascota",
       "temblor": "sismo", "terremoto": "sismo", "visita": "visita"}


def tokens(t):
    out = []
    for w in re.findall(r"[a-z0-9]+", norm(t)):
        if len(w) <= 2 or w in STOP:
            continue
        for prefix, canon in SYN.items():   # sinónimos mínimos (el mock no usa embeddings)
            if w.startswith(prefix) and prefix != "visita":
                w = canon
                break
        out.append(re.sub(r"(es|s)$", "", w) if len(w) > 4 else w)
    return set(out)


def extract(name, body):
    if name.lower().endswith(".pdf"):
        from pypdf import PdfReader
        return "\n\n".join((p.extract_text() or "") for p in PdfReader(io.BytesIO(body)).pages)
    return body.decode("utf-8")  # lanza UnicodeDecodeError -> documento fallido


def snapshot():
    """Lee el bucket y devuelve (nuevo_índice, fallidos)."""
    new, failed = {}, []
    paginator = s3.get_paginator("list_objects_v2")
    for page in paginator.paginate(Bucket=BUCKET, Prefix=PREFIX):
        for obj in page.get("Contents", []):
            name = obj["Key"][len(PREFIX):]
            if not name or "/" in name or name.startswith("."):
                continue
            try:
                body = s3.get_object(Bucket=BUCKET, Key=obj["Key"])["Body"].read()
                text = extract(name, body)
                paras = [p.strip() for p in re.split(r"\n\s*\n", text) if p.strip()]
                if len(paras) > 1 and "\n" not in paras[0] and paras[0].split("(")[0].strip().upper() == paras[0].split("(")[0].strip():
                    paras = paras[1:]          # descarta el título en mayúsculas
                if not paras:
                    raise ValueError("documento vacío")
                new[name] = {"etag": obj["ETag"], "paragraphs": paras}
            except Exception as exc:  # noqa: BLE001
                failed.append(f"{name}: {exc}")
    return new, failed


def run_job(job_id, quiet=False):
    def setj(**kw):
        with lock:
            jobs[job_id].update(kw, updatedAt=time.time())
    if not quiet:
        time.sleep(DELAY)
    setj(status="IN_PROGRESS")
    if not quiet:
        time.sleep(DELAY)
    new, failed = snapshot()
    with lock:
        old = dict(index)
        added = [f for f in new if f not in old]
        modified = [f for f in new if f in old and old[f]["etag"] != new[f]["etag"]]
        deleted = [f for f in old if f not in new]
        index.clear(); index.update(new)
    scanned = len(new) + len(failed)
    status = "FAILED" if failed and not new else "COMPLETE"
    setj(status=status, failureReasons=failed, statistics={
        "numberOfDocumentsScanned": scanned,
        "numberOfNewDocumentsIndexed": len(added),
        "numberOfModifiedDocumentsIndexed": len(modified),
        "numberOfDocumentsDeleted": len(deleted),
        "numberOfDocumentsFailed": len(failed),
        "numberOfMetadataDocumentsScanned": 0,
        "numberOfMetadataDocumentsModified": 0,
    })


def new_job(quiet=False):
    jid = ("BOOT" if quiet else "JOB") + uuid.uuid4().hex[:8].upper()
    now = time.time()
    with lock:
        jobs[jid] = {"knowledgeBaseId": KB, "dataSourceId": DS, "ingestionJobId": jid,
                     "status": "STARTING", "startedAt": now, "updatedAt": now,
                     "statistics": {"numberOfDocumentsScanned": 0, "numberOfDocumentsFailed": 0}}
    threading.Thread(target=run_job, args=(jid, quiet), daemon=True).start()
    return jid


def search(question, session_id):
    q = tokens(question)
    prev = sessions.get(session_id)
    if prev and len(question.split()) <= 3:   # seguimiento muy corto ("¿y los domingos?"): heredar contexto
        q |= tokens(prev)
    sessions[session_id] = question
    if not q:
        return []
    scored = []
    with lock:
        snap = dict(index)
    for fname, doc in snap.items():
        ftok = tokens(fname.rsplit(".", 1)[0].replace("-", " ").replace("_", " "))
        for para in doc["paragraphs"]:
            score = len(q & tokens(para)) + (0.5 if q & ftok else 0)
            scored.append((score, fname, para))
    scored.sort(key=lambda x: -x[0])
    min_score = 1 if len(q) <= 2 else 2
    hits, seen = [], set()
    best = scored[0][0] if scored else 0
    for score, fname, para in scored:
        if score < min_score or score < best * 0.7 or len(hits) == 2:
            break
        if para not in seen:
            seen.add(para); hits.append((fname, para))
    return hits


class H(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print("mock-bedrock:", fmt % args, flush=True)

    def _send(self, code, body, headers=None):
        raw = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(raw)

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(n) or b"{}") if n else {}

    def _job_route(self):
        m = re.match(r"^/knowledgebases/([^/]+)/datasources/([^/]+)/ingestionjobs/?([^/]*)$", self.path.split("?")[0])
        return m.groups() if m else None

    def do_GET(self):
        if self.path == "/health":
            return self._send(200, {"ok": True})
        r = self._job_route()
        if r and r[2]:
            with lock:
                j = jobs.get(r[2])
            if not j:
                return self._send(404, {"message": "job not found"}, {"x-amzn-errortype": "ResourceNotFoundException"})
            return self._send(200, {"ingestionJob": j})
        self._send(404, {"message": "not found"})

    def do_PUT(self):
        r = self._job_route()
        if r and not r[2]:
            with lock:
                active = any(j["status"] in ("STARTING", "IN_PROGRESS") for j in jobs.values())
            if active:
                return self._send(409, {"message": "Ya existe un job de ingesta en curso."}, {"x-amzn-errortype": "ConflictException"})
            jid = new_job()
            with lock:
                return self._send(202, {"ingestionJob": jobs[jid]})
        self._send(404, {"message": "not found"})

    def do_POST(self):
        r = self._job_route()
        if r and not r[2]:
            self._body()
            with lock:
                items = sorted(jobs.values(), key=lambda j: -j["startedAt"])[:10]
            return self._send(200, {"ingestionJobSummaries": items})
        if self.path.split("?")[0] == "/retrieveAndGenerate":
            b = self._body()
            question = (b.get("input") or {}).get("text", "")
            sid = b.get("sessionId") or uuid.uuid4().hex
            hits = search(question, sid)
            if not hits:
                return self._send(200, {"sessionId": sid, "output": {"text": NO_INFO}, "citations": []})
            text = "Según los documentos del condominio: " + " ".join(p.replace("\n", " ") for _, p in hits)
            refs = [{"content": {"text": p}, "location": {"type": "S3", "s3Location": {"uri": f"s3://{BUCKET}/{PREFIX}{f}"}}} for f, p in hits]
            return self._send(200, {"sessionId": sid, "output": {"text": text},
                                    "citations": [{"generatedResponsePart": {"textResponsePart": {"text": text}}, "retrievedReferences": refs}]})
        self._send(404, {"message": "not found"})


def bootstrap():
    for _ in range(60):  # espera a que LocalStack termine el seed
        try:
            s3.head_object(Bucket=BUCKET, Key="docs/.ready")
            break
        except Exception:  # noqa: BLE001
            time.sleep(2)
    new_job(quiet=True)
    print("mock-bedrock: índice inicial construido", flush=True)


if __name__ == "__main__":
    threading.Thread(target=bootstrap, daemon=True).start()
    ThreadingHTTPServer(("0.0.0.0", 9000), H).serve_forever()
