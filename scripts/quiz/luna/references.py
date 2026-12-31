"""Build edition-local reference packs. Keep selected passages intact and report omissions."""
from functools import lru_cache
from pathlib import Path
import re
from plan import DATA, ROOT, OUT, read, pack, digest

@lru_cache(maxsize=100)
def catalog(key):
    folder=DATA/"books"/key
    passages=folder/"passages.json"
    docs=read(passages)["passages"] if passages.exists() else []
    units=read(folder/"outline.json")["units"]
    metadata={}
    for file in (ROOT/"content/editions").glob("*/catalog.json"):
        for b in read(file).get("books",[]):
            if b.get("id")==key:
                metadata=b
    return docs, units, metadata

@lru_cache(maxsize=512)
def unit_summaries(key,number):
    results=[]
    for path in sorted((DATA/"books"/key/"lessons").glob(f"*u{number}-kp*.json")):
        lesson=read(path)
        if lesson["unitNumber"]!=number or lesson["bookId"]!=key: continue
        knowledge=lesson.get("knowledge") or {}
        if knowledge:
            results.append({k:knowledge[k] for k in ("point","core_concept","key_formula","common_mistakes") if knowledge.get(k)})
    return results

def enrich(ref):
    key=ref["book"]["id"]
    lesson=ref["lesson"]
    number=lesson["unitNumber"]
    docs,units,meta=catalog(key)
    context=pack([lesson,ref["knowledge"],ref["original"]])
    titles=set(re.findall("《([^》]+)》",context))|{lesson["title"]}
    ref["passages"]=[]
    sources=ref["passages"]
    ref["outline"]=[u for u in units if u["unit_number"]==number]
    if not ref["knowledge"]:
        ref["unit_notes"]=unit_summaries(key,number)
    ref["edition"]={k:meta[k] for k in ("sourceEdition","sourcePrinting","sourceTitle","sourcePdfSha256") if k in meta}
    def canonical(t):
        return re.sub(r"[（(](?:节选|一|二|三|四|其[一二三四五六七八九十]+)[）)]$", "", t.strip())
    def selected(t):
        return any(canonical(t)==canonical(x) for x in titles)
    for doc in docs:
        title=doc["title"]
        match=selected(title) or (len(title)>=3 and title in context)
        if not match and not (doc.get("unitNumber")==number and not ref["knowledge"]):
            continue
        text=" ".join(row["text"] for row in doc["sentences"] if row.get("text"))
        if text:
            sources.append(dict(source_id=doc["id"], title=title, pdfPage=doc.get("pdfPage"),
                                pages=doc.get("pageImages",[]), text=text))
    md=OUT/"sources"/(key+".md")
    if md.exists():
        sections=re.split(r"(?m)^## PDF page (\d+)\s*\n",md.read_text())
        for page,text in zip(sections[1::2],sections[2::2]):
            if key=="science-g6down" and number==4 and 66<=int(page)<=68 and (
                    "白醋" in context or "小苏打" in context):
                sources.append(dict(source_id=key+"-OCR",pdfPage=int(page),text=text))
    if meta.get("units"):
        ref["edition_units"]=[{k:u[k] for k in ("number","title","printedStart","physicalStart","physicalEnd","contentsEntries") if k in u}
                              for u in meta["units"] if u.get("number")==number]
    ref["unmatched_titles"]=sorted(t for t in titles-{lesson["title"]} if not any(
        canonical(t)==canonical(s.get("title","")) or "《"+t+"》" in s["text"] for s in sources))
    return ref

EXTRA="""
补充审校标准：
passages 为同册本地课文或带 PDF 页码的 OCR，已取消固定长度截断。正文优先于旧题答案，知识摘要用于定位，不可当原文。遇到未匹配的标题或证据冲突，先用有证据的同考点新题替换，不得编造。实验题限定该次观察或书中方案，逐项写清物质、单位与顺序，不假设固定配比。题目不要要求实际操作危险实验。
逐题试解两遍，排除能成立的第二种排列、同义词、多义短语、近似值判错。不要将 Hi/Hello 等近义词做一对一配对。匹配题右侧仅编号1至4，绝不能写5至8。每个词块最多14字。排序优先用数字、时间或有唯一因果的步骤。避免原文记忆题超出证据。低年级口语短句，不要强迫汉字键入。字数提示必须与实际答案字数一致，不能把答案填进口播。单个英文字母选项需改为有上下文的短语。答案或资料有争议必须标review。unmatched_titles 中的书名可能只是作品出处或跨册引用，不能凭书名推断其属于本单元；须考查原文细节时必须有直接证据，否则换成同考点且题面自足的任务。
"""
