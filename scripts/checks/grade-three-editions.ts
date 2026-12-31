/** Run after build-data. Pass --audio when the matching Web recordings are installed. */
import { checkSingleChoice } from './choice-key';
import assert from "node:assert/strict";
import { readFileSync, statSync } from "node:fs";
import path from "node:path";
import { gradeAnswer } from "../../packages/core/src/grade";
import { storyQuestion } from "../../packages/core/src/storyQuiz";
import type { BookStories, Lesson, Question, SiteIndex, BookPassages } from "../../packages/core/src/types";

const root = process.argv[2] ?? "apps/web/public";
const read = (file: string) => JSON.parse(readFileSync(file, "utf8"));
const index: SiteIndex = read(path.join(root, "data/index.json"));
const keys = new Set<string>();
const voices = new Set<string>();
const audio = (url?: string | null) => {
  if (!process.argv.includes("--audio")) return;
  assert.ok(url && /^\/audio\/[a-f0-9]{2}\/[a-f0-9]{64}\.mp3$/.test(url), url ?? "missing voice");
  if (!voices.has(url)) assert.ok(statSync(path.join(root, url)).size > 1000, url);
  voices.add(url);
};
// A price may have several equivalent spellings, e.g. 5元6分 and 5元0角6分.
function priceInFen(text: string): number | undefined {
  const digits = text.replace(/[零一二三四五六七八九]/g, c => String("零一二三四五六七八九".indexOf(c)));
  const match = /^(\d+)元(?:(\d)角)?(?:(\d{1,2})分)?$/.exec(digits);
  return match ? Number(match[1]) * 100 + Number(match[2] ?? 0) * 10 + Number(match[3] ?? 0) : undefined;
}

function check(q: Question, distribution?: Map<number, number[]>) {
  assert.ok(q.explanation && gradeAnswer(q, q.answer), q.question);
  assert.ok(!gradeAnswer(q, ""), q.question);
  const wrong = q.type === "choice" ? (q.answer === "A" ? "B" : "A")
    : q.type === "true_false" ? (q.answer === "对" ? "错" : "对")
    : q.type === "matching" ? "A-1,B-2,C-3,D-4"
    : q.type === "word_order" ? q.options.join(",") : "888888";
  assert.ok(!gradeAnswer(q, wrong), q.question);
  if (q.type === "word_order") {
    assert.deepEqual(q.answer.split(",").sort(), [...q.options].sort());
    assert.doesNotMatch(q.answer, /[A-Za-z][.!?],[a-z]/, q.question);
  }
  if (q.type === "choice") {
    const correct = checkSingleChoice(q);
    const amount = priceInFen(q.options[correct]);
    if (amount !== undefined) {
      assert.equal(q.options.filter(option => priceInFen(option) === amount).length, 1, q.question);
    }
    if (distribution) {
      const counts = distribution.get(q.options.length) ?? Array(q.options.length).fill(0);
      counts[correct]++;
      distribution.set(q.options.length, counts);
    }
  }
  audio(q.audio?.question);
  audio(q.audio?.explanation);
  q.options.forEach((_, i) => audio(q.audio?.options?.[i]));
}

for (const [catalog, primary, lessons, stories] of [
  ["beishida/math-g3up-2026", "g3up-2026", 41, 48],
  ["hujiao/english-g3up-2026", "english-g3up-2026", 24, 32],
] as const) {
  const plan = read("content/editions/" + catalog + ".json");
  const id = plan.bookId;
  const book = index.books.find(b => b.id === id);
  assert.ok(book && !book.supersedes && !book.supersededBy && book.hasStories && !book.storySourceId);
  assert.equal(book.publisherLabel, plan.publisherLabel);
  if (index.books.some(b => b.id === primary)) {
    assert.equal(index.books.find(b => b.grade === 3 && b.semester === "up" && b.subject === book.subject && !b.supersededBy)?.id, primary);
  }
  const dir = path.join(root, "data/books", id);
  const outline = read(path.join(dir, "outline.json"));
  assert.equal(outline.lessons.length, lessons);
  assert.deepEqual(outline.units.map((u: any) => [u.unit_number, u.title, u.label]),
    plan.units.map((u: any) => [u.number, u.title, u.label]));
  const library: BookStories = read(path.join(dir, "stories.json"));
  assert.equal(library.stories.length, stories);
  const stems = new Set<string>();
  const choiceCounts = new Map<number, number[]>();
  const related = new Set<string>();
  for (const unit of outline.units) {
    const ids = outline.lessons.filter((l: Lesson) => l.unitNumber === unit.unit_number).map((l: Lesson) => l.id);
    for (const key of [...ids, unit.examLessonId]) {
      assert.ok(key.startsWith(id + "-") && !keys.has(key));
      keys.add(key);
      const lesson: Lesson = read(path.join(dir, "lessons", key + ".json"));
      assert.ok(lesson.knowledge && lesson.bookId === id && lesson.id === key);
      const k = lesson.knowledge;
      for (const field of ["point", "core_concept", "key_formula", "tips"] as const) {
        if (k[field]) audio(k.audio?.[field]);
      }
      k.common_mistakes.forEach((_, i) => audio(k.audio?.common_mistakes?.[i]));
      assert.equal(lesson.questions.length, 6);
      assert.ok(new Set(lesson.questions.map(q => q.type)).size >= 3);
      for (const q of lesson.questions) {
        assert.ok(!stems.has(q.question), q.question);
        stems.add(q.question);
        check(q, choiceCounts);
      }
    }
    const group = library.stories.filter(s => s.unitNumber === unit.unit_number);
    assert.equal(group.length, Math.max(4, ids.length));
    assert.equal(new Set(group.map(s => s.storyIndex)).size, group.length);
    for (const s of group) {
      assert.ok(s.bookId === id && typeof s.lessonId === "string" && ids.includes(s.lessonId) && !keys.has(s.id));
      keys.add(s.id);
      related.add(s.lessonId);
      s.sentences.forEach(row => audio(row.audio));
      assert.equal(s.questions.length, 8);
      for (const q of s.questions) {
        assert.ok(q.evidence_sentence_indices?.length && q.evidence_sentence_indices.every(i => i >= 1 && i <= s.sentences.length));
        check(storyQuestion(q));
      }
    }
  }
  // Every regular lesson has a directly linked reader, even in the longer math units.
  for (const lesson of outline.lessons) assert.ok(related.has(lesson.id), lesson.id);
  for (const counts of choiceCounts.values()) {
    assert.ok(Math.max(...counts) - Math.min(...counts) <= 1, id + " " + counts.join(","));
  }
  if (book.subject === "english") {
    assert.ok(book.hasPassages);
    const p: BookPassages = read(path.join(dir, "passages.json"));
    assert.equal(p.passages.length, 8);
    for (const row of p.passages) row.sentences.forEach(s => audio(s.audio));
  }
  console.log(id, stems.size, "classroom questions,", stories, "stories,", stories * 8, "reading questions");
}
console.log("Verified audio files", voices.size);
