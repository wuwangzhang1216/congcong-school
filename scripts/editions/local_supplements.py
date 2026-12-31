"""Apply the installed local reading and exercise pack after release validation."""
import hashlib
import json
from pathlib import Path
import re
import shutil

ROOT = Path(__file__).resolve().parents[2]
PACK = ROOT / 'data/local-supplements'
PUBLIC = ROOT / 'apps/web/public'
DATA = PUBLIC / 'data'
BOOKS = DATA / 'books'
JT = 'english-g5up-jingtong-2026'


def read(path):
    return json.loads(path.read_text(encoding='utf-8'))


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')


def repair(text):
    text = re.sub(r'(\d+\.\d*)((?:\x08dot\{\d\})+)', lambda m:
                  m[1] + m[2].replace('\x08dot', r'\dot'), text)
    for bad, good in [('\x08div', r'\div'), ('\x00', r'\div'), ('\x07', r'\times'),
                      ('\x08igcirc', r'\bigcirc'), ('\x08lacksquare', r'\blacksquare'),
                      ('\x08dot', r'\cdot'), ('\text{ \x08 \x08 }', r'\bigcirc'),
                      ('\frac', r'\frac'), ('\times', r'\times'), ('\triangle', r'\triangle'),
                      ('\text{', r'\text{'), ('\rightarrow', r'\rightarrow'), ('\right', r'\right')]:
        text = text.replace(bad, good)
    return text


def cleaned(value):
    if isinstance(value, dict):
        return {k: cleaned(v) for k, v in value.items()}
    if isinstance(value, list):
        return [cleaned(v) for v in value]
    return repair(value) if isinstance(value, str) else value


def fix_questions(audio):
    # The legacy option map has no entries for independently voiced editions.
    # Leave these lessons untouched even on a text-only checkout.
    narrated = {f.parent.name for f in (ROOT / 'content/readers').glob('*/stories.json')}
    for path in BOOKS.glob('*/lessons/*.json'):
        if path.parent.parent.name in narrated:
            continue
        original = read(path)
        lesson = cleaned(original)
        for q in lesson['questions']:
            opts = q['options']
            sound = q['audio']
            if lesson['id'] == 'english-g5down-u4-exam' and q['id'] == 11:
                assert opts[1] == q['answer'] == 'ninth'
                opts[2] = 'nintth'
                sound['options'] = [audio[o] for o in opts]
            if '' in opts and '巨' in opts:
                opts[opts.index('')] = '匚'
            if opts:
                old = sound.get('options') or []
                sound['options'] = [old[i] if i < len(old) and old[i] else audio[o]
                                    for i, o in enumerate(opts)]
        if lesson != original:
            write(path, lesson)


def challenges(audio):
    book = 'g2up-2026'
    folder = BOOKS / book
    outline = read(folder / 'outline.json')
    rows = (ROOT / 'content/supplements/g2up-2026.tsv').read_text(encoding='utf-8').splitlines()
    for unit in outline['units']:
        n = unit['unit_number']
        if n in (101, 102):
            continue
        questions = []
        for row in rows:
            number, prompt, answer, b, c, explanation = row.split('\t')
            if int(number) != n:
                continue
            i = len(questions)
            opts = [b, c]
            opts.insert((n+i*2) % 3, answer)
            questions.append(dict(id=i+1, type='choice', score=5, difficulty=1+i//3,
                                  knowledge_point=unit['title'], question=prompt, options=opts,
                                  answer=answer, explanation=explanation,
                                  audio=dict(question=audio[prompt], options=[audio[o] for o in opts],
                                             explanation=audio[explanation])))
        assert len(questions) == 6
        eid = f'{book}-u{n}-exam'
        unit.update(examLessonId=eid, examQuestionCount=len(questions))
        total = len(unit['knowledge_points'])
        write(folder / 'lessons' / (eid+'.json'), dict(id=eid, title=f'第 {n} 单元挑战',
              bookId=book, unitNumber=n, unitTitle=unit['title'], kpIndex=total,
              kpTotal=total, questions=questions, knowledge=None))
    write(folder / 'outline.json', outline)


def readings():
    path = BOOKS / JT / 'passages.json'
    doc = read(path)
    originals = {p['id']: p for p in doc['passages']}
    additions = read(PACK / 'english.json')
    pages = PUBLIC / 'textbook-pages' / JT
    pages.mkdir(parents=True, exist_ok=True)
    for item in read(ROOT / 'docs/issue-62-source-evidence.json')['pages']:
        n = item['physicalPage']
        src = PACK / 'pages' / f'{n:03}.jpg'
        if hashlib.sha256(src.read_bytes()).hexdigest() != item['sha256']:
            raise ValueError(src)
        shutil.copyfile(src, pages / f'p{n}.jpg')

    def attach(p, nums):
        p.update(pdfPage=nums[0], pageHint=nums[0]-5,
                 pageImages=[f'/textbook-pages/{JT}/p{n}.jpg' for n in nums])
        return p

    doc['passages'] = []
    for u in (1, 2, 3, 101, 4, 5, 6, 102):
        if u < 100:
            p = originals[f'{JT}-p{u}']
            doc['passages'].append(attach(p, [[91],[91],[91,92],[92],[92,93],[93]][u-1]))
        for i, x in enumerate(additions, 1):
            if x['unit'] != u:
                continue
            title = (f'Unit {u} · ' if u < 100 else '') + x['title']
            p = dict(id=f'{JT}-supplement-{i}', bookId=JT, unitNumber=u, lessonNumber=i+6,
                     title=title, kind=('song' if 'Song' in title or 'Chant' in title else
                                        'dialogue' if '对话' in title else 'story' if 'Story' in title else 'prose'),
                     author='教材原页整理 · 合成朗读', language='English', curriculumRole='revision' if u > 100 else 'main',
                     sentences=x['sentences'])
            nums = x['pages']
            if x['title'].startswith('Lesson 1'):
                nums = [nums[0]-2, nums[0]-1] + nums
            doc['passages'].append(attach(p, nums))
    assert len(doc['passages']) == 50
    write(path, doc)


def chinese_practice(books, term, topics):
    """Arrange shared practice by topic, retaining references to the original lessons."""
    src = 'chinese-g' + term
    key = src + '-54-practice'
    evidence = read(ROOT / 'content/supplements/chinese-sources.json')[term]
    source_pdf = PACK / 'texts' / (term + '.pdf')
    if hashlib.sha256(source_pdf.read_bytes()).hexdigest() != evidence['sha256']:
        raise ValueError(source_pdf)
    pages = PUBLIC / 'textbook-pages' / key
    pages.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source_pdf, pages / 'book.pdf')
    for i in range(1, evidence['pages'] + 1):
        shutil.copyfile(PACK / 'texts' / term / f'p{i}.jpg', pages / f'p{i}.jpg')
    target = BOOKS / key
    label = '五四制·专题练习'
    title = books[src]['gradeName'] + books[src]['semesterName'] + '（' + label + '）'
    book = {k: books[src][k] for k in ['subject', 'subjectName', 'gradeName', 'semesterName', 'grade', 'semester']}
    book.update(id=key, fullName='语文'+title, textbookName=title, schoolSystem='5-4',
                publisherLabel='统编语文', sourceEdition='附教材原书，练习和听读按单元选编，选文可能与原书有差异',
                textbookPdf=f'/textbook-pages/{key}/book.pdf',
                editionLabel=label, unitsCount=8, hasPassages=True, storySourceId=src)
    outline = dict(bookId=key, textbook=title, grade=book['grade'], semester=book['semester'],
                   subject='chinese', schoolSystem='5-4', units=[], lessons=[])
    plan = [(src, n, None) for n in range(1, 9)]
    if term == '1up':
        plan[:4] = [(src, 2, None), (src, 3, [0, 1]), (src, 3, [2]), (src, 4, None)]
    if term == '5down':
        plan = plan[:2] + plan[3:] + [('chinese-g6down', 6, None)]
    if term in ('2up', '3up'):
        plan = [(src+'-2026', n, None) for n in range(1, 9)]
    pool = [plan[0][0]]
    if term == '5down':
        pool += ['chinese-g6up', 'chinese-g6down']
    passages = [p for k in pool for p in read(BOOKS / k / 'passages.json')['passages']]
    passages.extend(read(PACK / 'chinese.json').values())
    selected = []
    starts = sorted({page for unit in topics for page in unit.values()})
    for n, ((source, number, subset), names) in enumerate(zip(plan, topics), 1):
        original = read(BOOKS / source / 'outline.json')
        old = original['units'][number-1]
        metas = [m for m in original['lessons'] if m['unitNumber'] == number]
        if subset:
            metas = [metas[i] for i in subset]
        name = old['title']
        if term == '1up' and n in (2, 3):
            name = '单韵母与拼读' if n == 2 else '声母与拼写规则'
        prefix = f'{key}-u{n}'
        unit = dict(unit_number=n, title=name, knowledge_points=[], examLessonId=prefix+'-exam')
        outline['units'].append(unit)
        for i, meta in enumerate(metas):
            lesson = read(BOOKS / source / 'lessons' / (meta['id']+'.json'))
            lesson.update(id=f'{prefix}-kp{i+1}', bookId=key, unitNumber=n, unitTitle=name,
                          kpIndex=i, kpTotal=len(metas), sourceLessonId=meta['id'])
            write(target / 'lessons' / (lesson['id']+'.json'), lesson)
            outline['lessons'].append({k:lesson.get(k, meta[k]) for k in meta})
            unit['knowledge_points'].append(dict(name=lesson['title'],
                description=lesson['knowledge']['core_concept'], difficulty=2,
                question_types=sorted({q['type'] for q in lesson['questions']})))
        exam = read(BOOKS / source / 'lessons' / (old['examLessonId']+'.json'))
        if subset:
            exam['questions'] = exam['questions'][n-2::2]
        exam.update(id=prefix+'-exam', bookId=key, unitNumber=n, unitTitle=name,
                    title=f'第 {n} 单元挑战', kpIndex=len(metas), kpTotal=len(metas),
                    sourceLessonId=old['examLessonId'])
        unit['examQuestionCount'] = len(exam['questions'])
        write(target / 'lessons' / (exam['id']+'.json'), exam)
        for word, first in names.items():
            matches = [p for p in passages if re.sub(r'^\d+|\s+', '', p['title']).startswith(word)]
            if not matches:
                raise ValueError((term, word))
            for p in matches:
                start = first
                if p['title'] == '牛郎织女（二）':
                    start = 45
                if p['title'] == '繁 星（一五九）':
                    start = 42
                stop = min(next((j for j in starts if j > start), evidence['pages']+1), start+10)
                selected.append(dict(p, bookId=key, id=key+'-'+p['id'], sourcePassageId=p['id'],
                                     unitNumber=n, lessonNumber=len(selected)+1, pdfPage=start,
                                     pageHint=start-5, pageImages=[f'/textbook-pages/{key}/p{j}.jpg'
                                                                 for j in range(start,stop)]))
    assert len(outline['units']) == 8 and len({p['id'] for p in selected}) == len(selected)
    book['lessonsCount'] = len(outline['lessons'])
    books[key] = book
    write(target / 'outline.json', outline)
    write(target / 'passages.json', dict(bookId=key, subject='chinese', textbook=title, passages=selected))


def main():
    if not PACK.exists():
        print('Local supplement pack not installed. Keeping release content.')
        return
    index = read(DATA / 'index.json')
    books = {b['id']: b for b in index['books']}
    dest = PUBLIC / 'audio/supplement'
    dest.mkdir(parents=True, exist_ok=True)
    for f in PACK.glob('*.mp3'):
        shutil.copyfile(f, dest / f.name)
    audio = read(PACK / 'options.json')
    audio['匚'] = audio['']
    fix_questions(audio)
    challenges(audio)
    readings()
    books[JT]['textbookPdf'] = f'/textbook-pages/{JT}/book.pdf'
    shutil.copyfile(PACK / 'texts/jingtong.pdf', PUBLIC / 'textbook-pages' / JT / 'book.pdf')
    for term, topics in read(ROOT / 'content/supplements/chinese-54.json').items():
        chinese_practice(books, term, topics)
    for b in books.values():
        if b['subject'] in ('english', 'chinese') and not b.get('hasStories'):
            src = f"{b['subject']}-g{b['grade']}{b['semester']}"
            assert books[src]['hasStories']
            b['storySourceId'] = src
    index['books'] = list(books.values())
    lessons = [l for k in books for l in read(BOOKS / k / 'outline.json')['lessons']]
    index.update(totalLessons=len(lessons), totalQuestions=sum(l['questionCount'] for l in lessons))
    write(DATA / 'index.json', index)
    print('Local content:', len(books), 'books,', len(lessons), 'lessons')


if __name__ == '__main__':
    main()
