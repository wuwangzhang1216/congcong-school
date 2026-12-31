import assert from "node:assert/strict";
import { gradeAnswer } from "../../packages/core/src/grade";
import type { Question } from "../../packages/core/src/types";

/** Legacy banks store option text. Luna normally uses a label, with text taking precedence. */
export function checkSingleChoice(q: Question): number {
  assert.ok(q.options.length === 3 || q.options.length === 4, q.question);
  assert.equal(new Set(q.options).size, q.options.length, q.question);
  const text = q.options.indexOf(q.answer);
  const index = text >= 0 ? text : ["A", "B", "C", "D"].indexOf(q.answer);
  assert.ok(index >= 0 && index < q.options.length, q.question);
  q.options.forEach((_, i) => assert.equal(gradeAnswer(q, "ABCD"[i]), i === index, q.question));
  return index;
}
