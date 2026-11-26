import json
import sys
from datetime import datetime


def ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")) if s else None


def main():
    pods = json.load(sys.stdin)["items"]
    if not pods:
        print("подов нет")
        return
    t0 = min(ts(p["metadata"]["creationTimestamp"]) for p in pods)
    rel = lambda t: f"{(t - t0).total_seconds():6.0f}" if t else "     -"
    print(f"t=0: {t0.astimezone().strftime('%H:%M:%S')}")
    print(f"{'POD':34} {'PRIO':>6} {'NODE':12} {'создан':>6} {'назначен':>8} {'ожидание':>8} {'старт':>6} {'конец':>6}  ИТОГ")
    spans = []
    for p in sorted(pods, key=lambda p: p["metadata"]["creationTimestamp"]):
        st = p.get("status", {})
        cond = {c["type"]: c for c in st.get("conditions", [])}
        created = ts(p["metadata"]["creationTimestamp"])
        sched = ts(cond["PodScheduled"]["lastTransitionTime"]) if cond.get("PodScheduled", {}).get("status") == "True" else None
        cs = (st.get("containerStatuses") or [{}])[0].get("state", {})
        started = ts(cs.get("running", cs.get("terminated", {})).get("startedAt"))
        term = cs.get("terminated", {})
        outcome = term.get("reason") or st.get("phase", "?")
        if term:
            outcome += f" (exit {term.get('exitCode')})"
        if "DisruptionTarget" in cond:
            outcome += f", {cond['DisruptionTarget'].get('reason')}"
        if not sched and "PodScheduled" in cond:
            outcome += f", {cond['PodScheduled'].get('reason')}"
        wait = f"{(sched - created).total_seconds():8.0f}" if sched else "       -"
        if started and term.get("finishedAt"):
            spans.append((started, ts(term["finishedAt"])))
        print(f"{p['metadata']['name']:34} {p['spec'].get('priority', 0):>6} {p['spec'].get('nodeName') or '-':12} "
              f"{rel(created)} {rel(sched):>8} {wait} {rel(started)} {rel(ts(term.get('finishedAt')))}  {outcome}")
    print(f"подов {len(pods)}, завершённых {len(spans)}")


if __name__ == "__main__":
    main()
