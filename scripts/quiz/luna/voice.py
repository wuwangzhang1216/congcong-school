"""Low-rate Edge narration for screened questions only. Files remain local drafts."""
import json
import os
import re
import subprocess
import sys
from mutagen.mp3 import MP3
from plan import ROOT, OUT, digest, pack, read

AUDIO=OUT/"edge"
def manifest(folder):
    items={}
    links=[]
    for line in (folder/"screened.jsonl").read_text().splitlines():
        r=json.loads(line)
        q=r["candidate"]
        if r["errors"] or q["action"]=="review":
            continue
        text=q["spoken"].strip()
        if not text or re.search(r"https?://|<[^>]+>|_{2,}",text):
            continue
        en=not re.search("[一-鿿]",text) and bool(re.search("[a-zA-Z]",text))
        language="English" if en else "Chinese"
        voice="en-US-AnaNeural" if en else "zh-CN-XiaoxiaoNeural"
        key=digest(pack(["edge",voice,"-5%",text]).encode())
        rel=f"{key[:2]}/{key}.mp3"
        items[key]=dict(hash=key,audio_rel=rel,text=text,language=language,subject=r["subject"],grade=r["grade"],field="question")
        links.append(dict(lesson=r["lesson"],book=r["book"],slot=q["slot"],path=rel))
    return list(items.values()), links


def produce(folder):
    AUDIO.mkdir(exist_ok=True)
    items,links=manifest(folder)
    source=folder/"speech.json"
    source.write_text(pack({"items":items}))
    with (folder/"edge.log").open("a") as log:
        subprocess.run([sys.executable,str(ROOT/"scripts/tts/edge_tts_batch.py"),
                        "--manifest",str(source),"--audio-root",str(AUDIO),
                        "--workers","2","--requests-per-second","1","--max-retries","2",
                        "--report",str(folder/"speech-report.json")],stdout=log,stderr=subprocess.STDOUT,timeout=21600)
    valid=set()
    for item in items:
        path=AUDIO/item["audio_rel"]
        try:
            if path.stat().st_size>1000 and .25<MP3(path).info.length<120:
                valid.add(item["audio_rel"])
        except Exception:
            continue
    (folder/"voice-map.json").write_text(pack([x for x in links if x["path"] in valid]))
    (folder/"voice-status.json").write_text(pack(dict(ready=len(valid),planned=len(items),mapped=sum(x["path"] in valid for x in links))))

if __name__=="__main__":
    produce(OUT/sys.argv[1])
