import { promises as fs } from "fs";
import path from "path";
import { notFound } from "next/navigation";
import { SubjectBadge } from "@/components/SubjectBadge";
import { InnerHeader } from "@/components/InnerHeader";
import { AppShell } from "@/components/layout/AppShell";
import type { BookStories, SiteIndex } from "@/types";
import { Mascot } from "@/components/Mascot";
import { StoryCard } from "./StoryCard";

async function getIndex(): Promise<SiteIndex> {
  const p = path.join(process.cwd(), "public", "data", "index.json");
  return JSON.parse(await fs.readFile(p, "utf-8"));
}

async function getStories(bookId: string): Promise<BookStories | null> {
  const p = path.join(
    process.cwd(),
    "public",
    "data",
    "books",
    bookId,
    "stories.json",
  );
  try {
    return JSON.parse(await fs.readFile(p, "utf-8"));
  } catch {
    return null;
  }
}

export async function generateStaticParams() {
  const index = await getIndex();
  return index.books.filter(b => b.hasStories).map(b => ({ book: b.id }));
}

export default async function StoryListPage({
  params,
}: {
  params: Promise<{ book: string }>;
}) {
  const { book: bookId } = await params;
  const index = await getIndex();
  const book = index.books.find(b => b.id === bookId);
  if (!book) notFound();
  const doc = await getStories(bookId);
  if (!doc) notFound();

  // Group stories by unit
  const byUnit = new Map<number, typeof doc.stories>();
  for (const s of doc.stories) {
    if (!byUnit.has(s.unitNumber)) byUnit.set(s.unitNumber, []);
    byUnit.get(s.unitNumber)!.push(s);
  }
  // Preserve textbook order, including activities interleaved between numbered units.
  const units = [...byUnit.entries()];

  return (
    <AppShell centerMaxWidth={720}>
    <main className="min-h-screen bg-bg lg:bg-transparent">
      <InnerHeader
        backHref={`/book/${bookId}/`}
        title={`${book.textbookName}·故事`}
        subtitle={`${doc.stories.length} 篇故事 · 阅读理解`}
        badge={<SubjectBadge book={book} />}
        flatOnDesktop
      />

      <div className="max-w-md lg:max-w-none mx-auto px-4 lg:px-0 py-5 lg:pt-2 space-y-6">
        <div className="flex items-center gap-4 rounded-2xl border-2 border-secondary/25 bg-white p-4">
          <Mascot mood="wave" size={64} />
          <div><h2 className="text-xl font-bold text-ink">聪聪的故事时间</h2><p className="text-sm text-ink-light mt-1">选一个故事，一起听，一起发现。读完再说说你的想法。</p></div>
        </div>
        {units.map(([unitNum, stories]) => (
          <div key={unitNum}>
            <div className="text-xs font-extrabold text-ink-softer uppercase tracking-wider mb-2 px-1">
              {stories[0].unitLabel ?? `第${unitNum}单元`} · {stories[0].unitTitle}
            </div>
            <div className="space-y-3 lg:space-y-0 lg:grid lg:grid-cols-2 lg:gap-3">
              {stories.map(s => (
                <StoryCard key={s.id} story={s} bookId={bookId} />
              ))}
            </div>
          </div>
        ))}
      </div>
    </main>
    </AppShell>
  );
}
