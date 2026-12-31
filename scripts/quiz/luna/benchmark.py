"""One live synchronous lesson per subject, using the same bodies as Batch."""
import json
import time
from concurrent.futures import ThreadPoolExecutor
from jsonschema import ValidationError
from client import client, APIError
from plan import OUT, USD, read, reserve, digest
from validate import audit


def measure(req):
    ref = json.loads(req["body"]["input"])
    out = OUT / ("bench-" + req["custom_id"] + ".json")
    started = time.monotonic()
    if not out.exists():
        try:
            response = client().responses.create(**req["body"])
        except APIError as exc:
            return {"error": type(exc).__name__, "http": getattr(exc, "status_code", None),
                    "code": exc.code, "param": exc.param}
        out.write_text(response.model_dump_json())
    body = read(out)
    usage = body["usage"]
    result = dict(subject=ref["book"]["subject"], seconds=round(time.monotonic()-started, 2),
                  status=body["status"], request=req["custom_id"], input=usage["input_tokens"],
                  output=usage["output_tokens"], reasoning=usage["output_tokens_details"]["reasoning_tokens"],
                  usd=(usage["input_tokens"]+5*usage["output_tokens"])*2/USD)
    try:
        checked = audit(ref, body)
        result.update(types=[i["type"] for i in checked["questions"]], issues=checked["issues"])
        out.with_suffix(".candidate.json").write_text(json.dumps(checked, indent=2, ensure_ascii=False))
    except (KeyError, ValueError, TypeError, ValidationError) as e:
        result["invalid"] = str(e)[:150]
    return result


if __name__ == "__main__":
    pilot = read(OUT / "plan.json")["batches"][0]
    blob = (OUT / pilot["file"]).read_bytes()
    if digest(blob) != pilot["sha256"]:
        raise SystemExit("Modified batch")
    chosen = {}
    for line in blob.splitlines():
        req = json.loads(line)
        ref = json.loads(req["body"]["input"])
        if ref["knowledge"]:
            chosen.setdefault(ref["book"]["subject"], req)
    if len(chosen) != 4 or sum(reserve(r)*2 for r in chosen.values()) > USD/5:
        raise SystemExit("Benchmark must cover four subjects within $0.20")
    with ThreadPoolExecutor(max_workers=4) as pool:
        rows = list(pool.map(measure, chosen.values()))
    (OUT / "benchmark.json").write_text(json.dumps(rows, ensure_ascii=False, indent=2))
    print(rows)
