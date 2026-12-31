"""Read one local report. Never load credentials or contact either provider."""

import json
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
D = ROOT / "dist/luna-high/standard"


def read(path):
    return json.loads(path.read_bytes())


def status():
    with sqlite3.connect(f"file:{D / 'standard.sqlite'}?mode=ro", uri=True) as db:
        db.execute("begin")
        states = {
            kind + "_" + state: dict(requests=n, questions=q)
            for kind, state, n, q in db.execute(
                "select kind,state,count(*),sum(n) from calls group by kind,state"
            )
        }
        usable = db.execute("select count(*) from slots").fetchone()[0]
        skipped = dict(
            db.execute("select reason,count(*) from skipped group by reason")
        )
        budget, estimate = db.execute(
            "select sum(cost),sum(usd_est_nano) from calls"
        ).fetchone()
        direct = {
            tuple(x)
            for x in db.execute(
                "select book,lesson,slot from slots join calls using(uid) where kind='standard'"
            )
        }
    legacy = len(read(ROOT / "dist/ios-sync/voice-ready.json"))
    audio = read(D / "voice-ready.json")
    edge = read(D / "edge-progress.json")
    store = D / "updates/current.json"
    prior = read(D / "progress.json")
    release = ROOT / "dist/ios-sync/published.json"
    current = read(release) if release.exists() else {}
    stage = read(store) if store.exists() else {}
    active = (
        (D / "ACTIVATED.json").exists()
        and current.get("version") == stage.get("version")
        and bool(stage)
    )
    return dict(
        last_generation_snapshot=prior["updated"],
        requests=states,
        total_slots=read(D.parent / "plan.json")["total"]["questions"],
        existing=legacy,
        playable_including_existing=legacy + usable,
        unusable_new_slots=skipped,
        fully_narrated_including_existing=legacy + len(audio),
        fully_narrated_standard=sum(
            (a["book"], a["lesson"], a["slot"]) in direct for a in audio
        ),
        edge_new_work=edge,
        standard_estimate_usd=estimate / 1e9,
        standard_ceiling_including_open_usd=budget / 1e9,
        local_ios=stage or None,
        ios_project_tag=current.get("tag"),
        local_snapshot_activated=active,
        project_ceiling_with_original_reservations_usd=prior["legacy_reserved_usd"]
        + 3
        + budget / 1e9,
        standard_remaining_budget_usd=prior["standard_limit_usd"] - budget / 1e9,
        drained=(D / "DRAINED").exists(),
        staged=(D / "STAGED").exists(),
    )


if __name__ == "__main__":
    print(json.dumps(status(), indent=2, ensure_ascii=False))
